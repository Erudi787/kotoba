import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/backup.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory tmp;
  late AppDatabase app;
  late Backups backups;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kotoba_backup');
    app = AppDatabase.forTesting(NativeDatabase(File('${tmp.path}/live.sqlite')));
    backups = Backups(app);
  });

  tearDown(() async {
    await app.close();
    tmp.deleteSync(recursive: true);
  });

  /// [cards] reviewed cards with one log each, plus a study-list word and a
  /// setting.
  Future<void> seed({int cards = 3, int startId = 1}) async {
    for (var i = 0; i < cards; i++) {
      final id = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: 'vocab', contentId: startId + i, stability: Value(1.5 + i), reps: const Value(1)),
          );
      await app.into(app.reviewLogs).insert(
            ReviewLogsCompanion.insert(cardId: id, rating: 3, elapsedDaysSincePrior: 0)
                .copyWith(reviewedAt: Value(DateTime(2026, 3, 1 + i, 9))),
          );
    }
    await app.into(app.userWords).insert(
          UserWordsCompanion.insert(entryId: 1000 + startId, headword: '抹茶', reading: 'まっちゃ', meaning: 'matcha'),
        );
    await app.into(app.settings).insertOnConflictUpdate(SettingsCompanion.insert(key: 'quiz.mode', value: 'typing'));
  }

  Future<List<(int, double)>> cardsNow() async => [
        for (final c in await app.select(app.reviewCards).get()) (c.contentId, c.stability),
      ];

  test('export writes a dated snapshot that matches your progress', () async {
    await seed();
    final file = await backups.export(tmp, now: DateTime(2026, 11, 28));
    expect(p(file), 'kotoba-backup-2026-11-28.sqlite');

    final info = backups.inspect(file.path);
    final now = await backups.current();
    expect(info.cards, 3);
    expect(info.reviews, 3);
    expect(info.addedWords, 1);
    expect(info.lastReview, DateTime(2026, 3, 3, 9));
    expect((info.cards, info.reviews, info.addedWords, info.lastReview), (now.cards, now.reviews, now.addedWords, now.lastReview));
  });

  test('exporting twice on the same day replaces the file', () async {
    await seed();
    final a = await backups.export(tmp, now: DateTime(2026, 11, 28, 9));
    await seed(cards: 1, startId: 50);
    final b = await backups.export(tmp, now: DateTime(2026, 11, 28, 18));
    expect(a.path, b.path);
    expect(backups.inspect(b.path).cards, 4);
  });

  test('restore puts back exactly what was exported, and keeps a copy of what it replaced', () async {
    await seed();
    final backup = await backups.export(tmp);
    final exported = await cardsNow();

    // Progress moves on (and some is lost) after the backup...
    await app.delete(app.userWords).go();
    await seed(cards: 2, startId: 100);
    final before = await backups.current();

    final safetyDir = Directory('${tmp.path}/safety')..createSync();
    final safety = await backups.restore(backup.path, safetyDir);

    expect(await cardsNow(), exported);
    expect((await app.select(app.reviewLogs).get()).length, 3);
    expect((await app.select(app.userWords).get()).single.headword, '抹茶');
    expect((await app.select(app.settings).get()).single.value, 'typing');

    // ...and what was replaced is saved, so the restore can be undone.
    expect(p(safety), Backups.beforeRestoreName);
    expect(backups.inspect(safety.path).cards, before.cards);
    await backups.restore(safety.path, Directory('${tmp.path}/safety2')..createSync());
    expect((await backups.current()).cards, before.cards);
  });

  test('restored cards keep their review logs linked', () async {
    await seed();
    final backup = await backups.export(tmp);
    await app.delete(app.reviewLogs).go();
    await app.delete(app.reviewCards).go();
    await backups.restore(backup.path, tmp);
    final ids = {for (final c in await app.select(app.reviewCards).get()) c.id};
    for (final l in await app.select(app.reviewLogs).get()) {
      expect(ids, contains(l.cardId));
    }
  });

  test('an older (v1) backup restores its reviews; newer tables come back empty', () async {
    await seed();
    final backup = await backups.export(tmp);
    final old = raw.sqlite3.open(backup.path);
    old.execute('DROP TABLE user_words');
    old.execute('DROP TABLE recent_lookups');
    old.execute('DROP TABLE settings');
    old.execute('PRAGMA user_version = 1');
    old.dispose();

    expect(backups.inspect(backup.path).schemaVersion, 1);
    await backups.restore(backup.path, tmp);
    expect((await app.select(app.reviewCards).get()).length, 3);
    expect(await app.select(app.userWords).get(), isEmpty);
    expect(await app.select(app.settings).get(), isEmpty);
  });

  group('refuses what it should, leaving your progress alone', () {
    Future<void> expectRefused(String path, String messagePart) async {
      final before = await cardsNow();
      await expectLater(
        backups.restore(path, tmp),
        throwsA(isA<BackupException>().having((e) => e.message, 'message', contains(messagePart))),
      );
      expect(await cardsNow(), before);
    }

    test('not a database', () async {
      await seed();
      final f = File('${tmp.path}/notes.sqlite')..writeAsStringSync('hello');
      await expectRefused(f.path, "isn't a database");
    });

    test('a database, but not a kotoba backup', () async {
      await seed();
      final path = '${tmp.path}/other.sqlite';
      raw.sqlite3.open(path)
        ..execute('CREATE TABLE photos (id INTEGER)')
        ..dispose();
      await expectRefused(path, "isn't a kotoba backup");
    });

    test('from a newer version of the app', () async {
      await seed();
      final backup = await backups.export(tmp);
      raw.sqlite3.open(backup.path)
        ..execute('PRAGMA user_version = 99')
        ..dispose();
      await expectRefused(backup.path, 'newer version');
    });

    test('a backup that fails partway changes nothing (all or nothing)', () async {
      await seed();
      final backup = await backups.export(tmp);
      // Break it so the copy fails after the current data has been cleared:
      // review_logs without its required rating column.
      final broken = raw.sqlite3.open(backup.path);
      broken.execute('DROP TABLE review_logs');
      broken.execute('CREATE TABLE review_logs (id INTEGER PRIMARY KEY, card_id INTEGER)');
      broken.execute('INSERT INTO review_logs (card_id) VALUES (1)');
      broken.dispose();

      await seed(cards: 2, startId: 100);
      final before = await cardsNow();
      final logsBefore = (await app.select(app.reviewLogs).get()).length;
      await expectLater(backups.restore(backup.path, tmp), throwsA(anything));
      expect(await cardsNow(), before);
      expect((await app.select(app.reviewLogs).get()).length, logsBefore);
      // And the database is still usable (nothing left attached or locked).
      await seed(cards: 1, startId: 500);
      expect((await cardsNow()).length, before.length + 1);
    });
  });
}

String p(File f) => f.uri.pathSegments.last;
