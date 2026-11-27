import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'package:kotoba/data/app_database.dart';

/// kotoba_review_state.sqlite holds your actual review history, so the v1 -> v2
/// upgrade (which adds the recents and study-list tables) is tested against a
/// real v1-shaped FILE with data in it, not just a fresh in-memory database.
void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory tmp;
  late File file;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kotoba_migration');
    file = File('${tmp.path}/review_state.sqlite');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  /// Makes a database as the previous app version left it: the review tables
  /// holding real data, none of the v2 tables, user_version = 1.
  Future<void> writeV1File() async {
    final db = AppDatabase.forTesting(NativeDatabase(file));
    final cardId = await db.into(db.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 42,
            stability: const Value(3.1262),
            difficulty: const Value(5.3146),
            reps: const Value(2),
            lapses: const Value(1),
          ),
        );
    await db.into(db.reviewLogs).insert(
          ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 4),
        );
    await db.close();

    final v1 = raw.sqlite3.open(file.path);
    v1.execute('DROP TABLE recent_lookups');
    v1.execute('DROP TABLE user_words');
    v1.execute('DROP TABLE settings');
    v1.execute('PRAGMA user_version = 1');
    v1.dispose();
  }

  int userVersion() {
    final db = raw.sqlite3.open(file.path, mode: raw.OpenMode.readOnly);
    try {
      return db.select('PRAGMA user_version').first['user_version'] as int;
    } finally {
      db.dispose();
    }
  }

  Set<String> tables() {
    final db = raw.sqlite3.open(file.path, mode: raw.OpenMode.readOnly);
    try {
      return {
        for (final r in db.select("SELECT name FROM sqlite_master WHERE type = 'table'"))
          r['name'] as String,
      };
    } finally {
      db.dispose();
    }
  }

  test('the v1 fixture really is v1 (so the test below proves something)', () async {
    await writeV1File();
    expect(userVersion(), 1);
    expect(tables(), isNot(contains('recent_lookups')));
    expect(tables(), isNot(contains('user_words')));
  });

  test('upgrading keeps every review card and log, and adds the new tables', () async {
    await writeV1File();

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);

    final cards = await db.select(db.reviewCards).get();
    expect(cards, hasLength(1));
    expect(cards.single.contentType, 'vocab');
    expect(cards.single.contentId, 42);
    expect(cards.single.stability, closeTo(3.1262, 1e-9));
    expect(cards.single.difficulty, closeTo(5.3146, 1e-9));
    expect(cards.single.reps, 2);
    expect(cards.single.lapses, 1);

    final logs = await db.select(db.reviewLogs).get();
    expect(logs, hasLength(1));
    expect(logs.single.rating, 3);
    expect(logs.single.elapsedDaysSincePrior, 4);

    // The new tables exist and work.
    await db.into(db.recentLookups).insert(
          RecentLookupsCompanion.insert(
            entryId: const Value(1),
            headword: '食',
            reading: 'しょく',
            meaning: 'eating',
          ),
        );
    await db.into(db.userWords).insert(
          UserWordsCompanion.insert(entryId: 1, headword: '食', reading: 'しょく', meaning: 'eating'),
        );
    expect(await db.select(db.recentLookups).get(), hasLength(1));
    expect(await db.select(db.userWords).get(), hasLength(1));

    await db.close();
    expect(userVersion(), 3);
    expect(tables(), containsAll(['review_cards', 'review_logs', 'recent_lookups', 'user_words', 'settings']));
  });

  test('upgrading from v2 keeps the study list and recents, and adds settings', () async {
    // A v2 file as the previous release leaves it: made by the app itself,
    // with rows in every v2 table, then the settings table taken away.
    final before = AppDatabase.forTesting(NativeDatabase(file));
    await before.into(before.reviewCards).insert(ReviewCardsCompanion.insert(contentType: 'vocab', contentId: 42));
    await before.into(before.recentLookups).insert(
          RecentLookupsCompanion.insert(entryId: const Value(1), headword: '食', reading: 'しょく', meaning: 'eating'),
        );
    await before.into(before.userWords).insert(
          UserWordsCompanion.insert(entryId: 9, headword: '抹茶', reading: 'まっちゃ', meaning: 'matcha'),
        );
    await before.close();
    final v2 = raw.sqlite3.open(file.path);
    v2.execute('DROP TABLE settings');
    v2.execute('PRAGMA user_version = 2');
    v2.dispose();
    expect(tables(), isNot(contains('settings')));

    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);
    expect((await db.select(db.reviewCards).get()).single.contentId, 42);
    expect((await db.select(db.recentLookups).get()).single.headword, '食');
    expect((await db.select(db.userWords).get()).single.headword, '抹茶');

    await db.into(db.settings).insert(SettingsCompanion.insert(key: 'k', value: 'v'));
    expect((await db.select(db.settings).get()).single.value, 'v');

    await db.close();
    expect(userVersion(), 3);
  });

  test('a brand-new install gets every table at v3', () async {
    final db = AppDatabase.forTesting(NativeDatabase(file));
    await db.select(db.reviewCards).get(); // forces creation
    await db.close();

    expect(userVersion(), 3);
    expect(tables(), containsAll(['review_cards', 'review_logs', 'recent_lookups', 'user_words', 'settings']));
  });

  test('a word can be on the study list only once', () async {
    final db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(db.close);

    Future<int> add() => db.into(db.userWords).insert(
          UserWordsCompanion.insert(entryId: 7, headword: '食', reading: 'しょく', meaning: 'eating'),
        );
    await add();
    await expectLater(add(), throwsA(anything));
  });
}
