import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_activity.dart';
import 'package:kotoba/data/dictionary_models.dart';

DictionaryEntry entry(int id, String headword, {String? reading, List<String> glosses = const ['to eat']}) =>
    DictionaryEntry(
      id: id,
      headword: headword,
      reading: reading ?? headword,
      common: true,
      forms: const [],
      senses: [
        EntrySense(
          index: 0,
          pos: const [],
          misc: const [],
          field: const [],
          dialect: const [],
          note: '',
          onlyForms: const [],
          glosses: glosses,
          seeAlso: const [],
          antonyms: const [],
        ),
      ],
    );

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase app;
  late ContentDatabase content;
  late DictionaryActivity activity;

  setUp(() {
    app = AppDatabase.forTesting(NativeDatabase.memory());
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    activity = DictionaryActivity(app: app, content: content);
  });

  group('recents', () {
    final t0 = DateTime(2026, 6, 1, 9);

    test('newest first', () async {
      await activity.recordLookup(entry(1, '食べる', reading: 'たべる'), now: t0);
      await activity.recordLookup(entry(2, '飲む', reading: 'のむ'), now: t0.add(const Duration(minutes: 1)));
      await activity.recordLookup(entry(3, '見る', reading: 'みる'), now: t0.add(const Duration(minutes: 2)));

      expect((await activity.recent()).map((r) => r.headword), ['見る', '飲む', '食べる']);
    });

    test('looking a word up again moves it to the top, without duplicating it', () async {
      await activity.recordLookup(entry(1, '食べる'), now: t0);
      await activity.recordLookup(entry(2, '飲む'), now: t0.add(const Duration(minutes: 1)));
      await activity.recordLookup(entry(1, '食べる'), now: t0.add(const Duration(minutes: 2)));

      final recents = await activity.recent();
      expect(recents.map((r) => r.entryId), [1, 2]);
    });

    test('stores what is needed to draw the row without the dictionary', () async {
      await activity.recordLookup(
        entry(1, '食べる', reading: 'たべる', glosses: ['to eat', 'to live on', 'a', 'b']),
        now: t0,
      );
      final r = (await activity.recent()).single;
      expect(r.reading, 'たべる');
      expect(r.meaning, 'to eat; to live on; a', reason: 'first three glosses');
    });

    test('keeps only the newest ${DictionaryActivity.maxRecents}', () async {
      for (var i = 0; i < DictionaryActivity.maxRecents + 5; i++) {
        await activity.recordLookup(entry(i, 'w$i'), now: t0.add(Duration(minutes: i)));
      }
      final all = await activity.recent(limit: 100);
      expect(all, hasLength(DictionaryActivity.maxRecents));
      expect(all.first.headword, 'w${DictionaryActivity.maxRecents + 4}');
      expect(all.map((r) => r.headword), isNot(contains('w0')), reason: 'the oldest were dropped');
    });

    test('respects the limit and can be cleared', () async {
      for (var i = 0; i < 5; i++) {
        await activity.recordLookup(entry(i, 'w$i'), now: t0.add(Duration(minutes: i)));
      }
      expect(await activity.recent(limit: 3), hasLength(3));

      await activity.clearRecents();
      expect(await activity.recent(), isEmpty);
    });
  });

  group('study list', () {
    test('adding a word stores it, and adding it twice is harmless', () async {
      final e = entry(10, '頂く', reading: 'いただく', glosses: ['to eat', 'to receive']);
      final first = await activity.addToStudyList(e);
      final again = await activity.addToStudyList(e);

      expect(again.id, first.id);
      expect(await app.select(app.userWords).get(), hasLength(1));
      expect(first.headword, '頂く');
      expect(first.meaning, 'to eat; to receive');
    });

    test('userWord finds a word on the list and not one that is not', () async {
      await activity.addToStudyList(entry(10, '頂く'));
      expect(await activity.userWord(10), isNotNull);
      expect(await activity.userWord(11), isNull);
    });

    test('a word you have not studied can be taken back off', () async {
      await activity.addToStudyList(entry(10, '頂く'));
      expect(await activity.removeFromStudyList(10), isTrue);
      expect(await activity.userWord(10), isNull);
    });

    test('a word you have started studying cannot be removed (it would orphan its history)', () async {
      final word = await activity.addToStudyList(entry(10, '頂く'));
      await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: 'user', contentId: word.id),
          );

      expect(await activity.removeFromStudyList(10), isFalse);
      expect(await activity.userWord(10), isNotNull);
    });

    test('removing a word that is not on the list is a no-op', () async {
      expect(await activity.removeFromStudyList(99), isFalse);
    });

    test('knows when a word is already in the bundled N5/N4 deck', () async {
      await content.into(content.vocab).insert(
            VocabCompanion.insert(
              kanjiForm: const Value('食べる'),
              reading: 'たべる',
              meaning: 'to eat',
              jlptLevel: 'N5',
            ),
          );
      await content.into(content.vocab).insert(
            VocabCompanion.insert(reading: 'とても', meaning: 'very', jlptLevel: 'N5'),
          );

      expect(await activity.isInBundledDeck(entry(1, '食べる', reading: 'たべる')), isTrue);
      expect(await activity.isInBundledDeck(entry(2, 'とても')), isTrue, reason: 'kana-only word');
      expect(await activity.isInBundledDeck(entry(3, '頂く', reading: 'いただく')), isFalse);
    });
  });
}
