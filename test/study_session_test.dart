import 'package:drift/drift.dart';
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

  Future<int> seedVocab(String kanjiForm, String reading, String meaning, {String tier = 'N5'}) async {
    return content.into(content.vocab).insert(
          VocabCompanion.insert(
            kanjiForm: Value(kanjiForm),
            reading: reading,
            meaning: meaning,
            jlptLevel: tier,
          ),
        );
  }

  Future<int> seedKanji(String character, {String tier = 'N5', String components = ''}) async {
    return content.into(content.kanji).insert(
          KanjiCompanion.insert(
            character: character,
            meanings: 'meaning of $character',
            onyomi: 'on',
            kunyomi: 'kun',
            jlptLevel: tier,
            components: components,
          ),
        );
  }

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
}
