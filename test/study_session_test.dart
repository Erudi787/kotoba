import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/study_session.dart';

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late ContentDatabase content;
  late AppDatabase app;
  late StudySession session;

  setUp(() {
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    app = AppDatabase.forTesting(NativeDatabase.memory());
    session = StudySession(content: content, app: app);
  });

  Future<int> seedVocab(
    String kanjiForm,
    String reading,
    String meaning, {
    String tier = 'N5',
    int? rank,
  }) async {
    return content.into(content.vocab).insert(
          VocabCompanion.insert(
            kanjiForm: Value(kanjiForm),
            reading: reading,
            meaning: meaning,
            jlptLevel: tier,
            frequencyRank: Value(rank),
          ),
        );
  }

  Future<int> seedKanji(
    String character, {
    String tier = 'N5',
    String components = '',
    int? rank,
  }) async {
    return content.into(content.kanji).insert(
          KanjiCompanion.insert(
            character: character,
            meanings: 'meaning of $character',
            onyomi: 'on',
            kunyomi: 'kun',
            jlptLevel: tier,
            components: components,
            frequencyRank: Value(rank),
          ),
        );
  }

  test('new words come most-common-first, across tiers, unranked last', () async {
    // Inserted in the "wrong" order on purpose: id order must not matter.
    await seedVocab('稀', 'まれ', 'rare', rank: null);
    await seedVocab('次', 'つぎ', 'next (N4 tier, but common)', tier: 'N4', rank: 2);
    await seedVocab('猫', 'ねこ', 'cat (N5 tier, less common)', rank: 40);
    await seedVocab('日', 'ひ', 'day', rank: 1);

    final queue = await session.buildQueue();
    expect(queue.map((i) => i.headword), ['日', '次', '猫', '稀']);
  });

  test('new kanji stay N5-before-N4, then most-common-first within a tier', () async {
    await seedKanji('難', tier: 'N4', rank: 1); // most common overall, but N4
    await seedKanji('猫', tier: 'N5', rank: 90);
    await seedKanji('日', tier: 'N5', rank: 1);
    await seedKanji('稀', tier: 'N5', rank: null);

    final queue = await session.buildQueue();
    expect(queue.map((i) => i.headword), ['日', '猫', '稀', '難']);
  });

  test('N3 kanji come after N5 and N4, even when more common', () async {
    await seedKanji('政', tier: 'N3', rank: 1); // the most common of all, but N3
    await seedKanji('難', tier: 'N4', rank: 50);
    await seedKanji('日', tier: 'N5', rank: 400);
    await seedKanji('議', tier: 'N3', rank: 2);

    final queue = await session.buildQueue();
    expect(queue.map((i) => i.headword), ['日', '難', '政', '議']);
  });

  test('grading the same card twice updates it in place, not a duplicate row', () async {
    await seedKanji('水');
    await seedVocab('水', 'みず', 'water');

    final queue = await session.buildQueue();
    final item = queue.firstWhere((i) => i.kind == ContentKind.vocab);

    await session.grade(item, Rating.good, now: DateTime.utc(2026, 1, 1));

    final afterFirst = await app.select(app.reviewCards).get();
    expect(afterFirst, hasLength(1));
    expect(afterFirst.single.reps, 1);

    // Re-fetch as the queue would the next day -- this is the state a real
    // second review starts from, not the stale pre-review item.
    final requeued = await session.buildQueue(now: DateTime.utc(2026, 1, 10));
    final dueItem = requeued.firstWhere((i) => i.kind == ContentKind.vocab && !i.isNew);
    await session.grade(dueItem, Rating.good, now: DateTime.utc(2026, 1, 10));

    final afterSecond = await app.select(app.reviewCards).get();
    expect(afterSecond, hasLength(1), reason: 'second review must update, not duplicate, the row');
    expect(afterSecond.single.reps, 2);
  });

  test('due cards are prioritized over new ones and filled up to the cap', () async {
    final dueKanjiId = await seedKanji('休');
    await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'kanji',
            contentId: dueKanjiId,
            due: Value(DateTime.utc(2020, 1, 1)),
          ),
        );

    for (var i = 0; i < 5; i++) {
      await seedVocab('新$i', 'しん$i', 'new word $i');
    }

    final queue = await session.buildQueue(cap: 3, now: DateTime.utc(2026, 1, 1));
    expect(queue, hasLength(3));
    expect(queue.first.contentId, dueKanjiId);
    expect(queue.first.isNew, isFalse);
    expect(queue.skip(1).every((i) => i.isNew), isTrue);
  });

  test('vocab word with kanji carries a component breakdown; kana-only does not', () async {
    // Same JSON shape tool/seed_db/build_content_db.py writes.
    await seedKanji(
      '休',
      components: '[{"c":"⺅","m":"person","on":"","kun":""},'
          '{"c":"木","m":"tree","on":"ボク, モク","kun":"き, こ-"}]',
    );
    await seedVocab('休む', 'やすむ', 'to rest');
    await seedVocab('とても', 'とても', 'very');

    final queue = await session.buildQueue();
    final kanjiWord = queue.firstWhere((i) => i.headword == '休む');
    final kanaWord = queue.firstWhere((i) => i.headword == 'とても');

    expect(kanjiWord.kanjiBreakdown, hasLength(1));
    final components = kanjiWord.kanjiBreakdown.single.components;
    expect(components.map((c) => c.character), ['⺅', '木']);
    expect(components.map((c) => c.meaning), ['person', 'tree']);

    // A real kanji component carries its readings; a bare radical shape has none.
    expect(components[1].hasReading, isTrue);
    expect(components[1].onyomi, 'ボク, モク');
    expect(components[1].kunyomi, 'き, こ-');
    expect(components[1].readings, 'ボク, モク / き, こ-');
    expect(components[0].hasReading, isFalse);

    expect(kanaWord.kanjiBreakdown, isEmpty);
  });

  group('todaySummary', () {
    final now = DateTime(2026, 6, 15, 12);

    Future<void> dueCard(int id) => app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: id,
            due: Value(DateTime(2026, 6, 1)),
          ),
        );

    test('new cards fill whatever room the due cards leave in the session', () async {
      for (var i = 0; i < 30; i++) {
        await seedVocab('語$i', 'ご$i', 'word $i', rank: i + 1);
      }
      for (var id = 1; id <= 3; id++) {
        await dueCard(id);
      }

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.dueCount, 3);
      expect(s.newCount, 12, reason: '15-card session minus 3 due');
      expect(s.isEmpty, isFalse);
    });

    test('a due backlog bigger than the cap leaves no room for new cards', () async {
      for (var i = 0; i < 40; i++) {
        await seedVocab('語$i', 'ご$i', 'word $i', rank: i + 1);
      }
      for (var id = 1; id <= 20; id++) {
        await dueCard(id);
      }

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.dueCount, 20, reason: 'the real due count, not capped');
      expect(s.newCount, 0);
    });

    test('new cards are limited by what is actually left to introduce', () async {
      await seedVocab('語', 'ご', 'word');
      await seedKanji('日');

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.newCount, 2);
    });

    test('totalCards counts what has been started; nextDue is the earliest future date', () async {
      await seedVocab('語', 'ご', 'word');
      await seedKanji('日');
      await dueCard(1); // due long ago: counts as due, not as "next"
      await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(
              contentType: 'kanji',
              contentId: 1,
              due: Value(DateTime(2026, 6, 20)),
            ),
          );
      await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(
              contentType: 'kanji',
              contentId: 2,
              due: Value(DateTime(2026, 7, 1)),
            ),
          );

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.totalCards, 3);
      expect(s.dueCount, 1);
      expect(s.nextDue, DateTime(2026, 6, 20));
    });

    Future<int> cardWith(String type, int contentId, List<DateTime> logTimes) async {
      final cardId = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: type, contentId: contentId),
          );
      for (final t in logTimes) {
        await app.into(app.reviewLogs).insert(
              ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0)
                  .copyWith(reviewedAt: Value(t)),
            );
      }
      return cardId;
    }

    test('recentDays marks the last 7 days you studied, oldest first, today last', () async {
      // now is Mon 15 Jun: the window is Tue 9 .. Mon 15.
      await cardWith('vocab', 1, [
        DateTime(2026, 6, 15, 9), // today
        DateTime(2026, 6, 13, 20), // two days ago
        DateTime(2026, 6, 8, 12), // 7 days ago: outside the window
      ]);

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.recentDays, [false, false, false, false, true, false, true]);
    });

    test('recentDays is all false before any review', () async {
      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.recentDays, List.filled(7, false));
    });

    test('metToday lists cards whose first review was today, in order', () async {
      await seedVocab('語', 'ご', 'word'); // vocab id 1
      await seedKanji('日'); // kanji id 1
      await seedKanji('月'); // kanji id 2
      // Seen yesterday and again today: reviewed, but not "met" today.
      await cardWith('vocab', 1, [DateTime(2026, 6, 14, 10), DateTime(2026, 6, 15, 8)]);
      // First ever review today, later one first in the clock order.
      await cardWith('kanji', 2, [DateTime(2026, 6, 15, 9)]);
      await cardWith('kanji', 1, [DateTime(2026, 6, 15, 10)]);

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.metToday.map((m) => m.headword), ['月', '日']);
      expect(s.metToday.first.kind, ContentKind.kanji);
      expect(s.metToday.first.meaning, 'meaning of 月');
    });

    test('metToday counts a card once even if it was rated twice today', () async {
      await seedVocab('語', 'ご', 'word');
      await cardWith('vocab', 1, [DateTime(2026, 6, 15, 9), DateTime(2026, 6, 15, 9, 30)]);

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.metToday, hasLength(1));
    });

    test('metToday is empty when nothing was reviewed today', () async {
      await seedVocab('語', 'ご', 'word');
      await cardWith('vocab', 1, [DateTime(2026, 6, 14, 10)]);

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.metToday, isEmpty);
    });

    test('nextDue is null when nothing is scheduled ahead', () async {
      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.nextDue, isNull);
      expect(s.totalCards, 0);
    });

    test('nothing due and nothing left to introduce is empty', () async {
      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.isEmpty, isTrue);
    });

    test("reviewedToday counts today's reviews only", () async {
      final cardId = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: 'vocab', contentId: 1),
          );
      Future<void> logAt(DateTime t) => app.into(app.reviewLogs).insert(
            ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0)
                .copyWith(reviewedAt: Value(t)),
          );
      await logAt(DateTime(2026, 6, 14, 23, 59)); // yesterday
      await logAt(DateTime(2026, 6, 15, 0, 1)); // today
      await logAt(DateTime(2026, 6, 15, 9)); // today

      final s = await session.todaySummary(cap: 15, now: now);
      expect(s.reviewedToday, 2);
    });
  });

  test('streak counts consecutive active days and does not reset on a gap', () async {
    Future<void> logOn(DateTime day) async {
      final cardId = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: 'vocab', contentId: day.millisecondsSinceEpoch),
          );
      await app.into(app.reviewLogs).insert(
            ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0)
                .copyWith(reviewedAt: Value(day)),
          );
    }

    await logOn(DateTime.utc(2026, 1, 5));
    await logOn(DateTime.utc(2026, 1, 6));
    await logOn(DateTime.utc(2026, 1, 7));

    // Two days after the last active day -- streak should still read 3,
    // just not "active today".
    final streak = await session.streak(now: DateTime.utc(2026, 1, 9));
    expect(streak.count, 3);
    expect(streak.activeToday, isFalse);
  });

  group('words added from the Dictionary', () {
    Future<int> addWord(String headword, String reading, String meaning, {DateTime? at}) {
      return app.into(app.userWords).insert(
            UserWordsCompanion.insert(
              entryId: headword.hashCode,
              headword: headword,
              reading: reading,
              meaning: meaning,
            ).copyWith(addedAt: at == null ? const Value.absent() : Value(at)),
          );
    }

    test('come first in the queue, oldest added first, ahead of bundled new words', () async {
      await seedVocab('猫', 'ねこ', 'cat', rank: 1);
      await addWord('抹茶', 'まっちゃ', 'powdered green tea', at: DateTime(2026, 1, 2));
      await addWord('侘寂', 'わびさび', 'rustic simplicity', at: DateTime(2026, 1, 1));

      final queue = await session.buildQueue(cap: 15, now: DateTime(2026, 2, 1));

      expect(queue.map((i) => i.headword), ['侘寂', '抹茶', '猫']);
      expect(queue.take(2).every((i) => i.kind == ContentKind.user && i.isNew), isTrue);
      expect(queue.last.kind, ContentKind.vocab);
    });

    test('respect the session cap', () async {
      for (var i = 0; i < 5; i++) {
        await addWord('語$i', 'ご$i', 'word $i');
      }
      final queue = await session.buildQueue(cap: 3);
      expect(queue.length, 3);
      expect(queue.every((i) => i.kind == ContentKind.user), isTrue);
    });

    test('grading creates a "user" card; it then comes back when due, not as new', () async {
      final id = await addWord('抹茶', 'まっちゃ', 'powdered green tea');
      final t0 = DateTime(2026, 3, 1, 9);

      final item = (await session.buildQueue(cap: 15, now: t0)).single;
      expect(item.contentId, id);
      await session.grade(item, Rating.good, now: t0);

      final card = await app.select(app.reviewCards).getSingle();
      expect(card.contentType, 'user');
      expect(card.contentId, id);

      // Not new any more, and not due yet.
      expect(await session.buildQueue(cap: 15, now: t0), isEmpty);

      final later = await session.buildQueue(cap: 15, now: t0.add(const Duration(days: 30)));
      expect(later.single.headword, '抹茶');
      expect(later.single.isNew, isFalse);
      expect(later.single.kind, ContentKind.user);
    });

    test('a kanji word gets the same breakdown as bundled vocab', () async {
      await seedKanji('茶');
      await addWord('抹茶', 'まっちゃ', 'powdered green tea');
      // (the seeded kanji is also queued as a new kanji card; pick the word)
      final item = (await session.buildQueue(cap: 15)).firstWhere((i) => i.kind == ContentKind.user);
      expect(item.kanjiBreakdown.map((k) => k.character), ['茶']);
    });

    test('a kana-only word has no breakdown', () async {
      await addWord('ふむ', 'ふむ', 'hmm');
      expect((await session.buildQueue(cap: 15)).single.kanjiBreakdown, isEmpty);
    });

    test('are counted on Home, and what you met today includes them', () async {
      final t0 = DateTime(2026, 3, 1, 9);
      await addWord('抹茶', 'まっちゃ', 'powdered green tea');
      await addWord('侘寂', 'わびさび', 'rustic simplicity');

      var summary = await session.todaySummary(now: t0);
      expect(summary.newCount, 2);
      expect(summary.totalCards, 0);

      final item = (await session.buildQueue(cap: 15, now: t0)).first;
      await session.grade(item, Rating.good, now: t0);

      summary = await session.todaySummary(now: t0);
      expect(summary.newCount, 1);
      expect(summary.totalCards, 1);
      expect(summary.metToday.single.headword, item.headword);
      expect(summary.metToday.single.kind, ContentKind.user);
    });

    test('a card whose word was removed is skipped, not a crash', () async {
      final id = await addWord('抹茶', 'まっちゃ', 'powdered green tea');
      final t0 = DateTime(2026, 3, 1, 9);
      await session.grade((await session.buildQueue(cap: 15, now: t0)).single, Rating.good, now: t0);
      await (app.delete(app.userWords)..where((t) => t.id.equals(id))).go();

      expect(await session.buildQueue(cap: 15, now: t0.add(const Duration(days: 30))), isEmpty);
    });
  });
}
