import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/miss_log.dart';
import 'package:kotoba/data/quiz.dart';
import 'package:kotoba/data/settings_store.dart';
import 'package:kotoba/data/study_session.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase app;
  late ContentDatabase content;
  late StudySession session;
  late MissLog log;
  final t0 = DateTime(2026, 11, 1, 9);

  setUp(() async {
    app = AppDatabase.forTesting(NativeDatabase.memory());
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    session = StudySession(content: content, app: app);
    log = MissLog(app);
    var rank = 1;
    for (final (k, r, m) in const [
      ('食べる', 'たべる', 'to eat'),
      ('学校', 'がっこう', 'school'),
      ('飲む', 'のむ', 'to drink'),
      ('見る', 'みる', 'to see'),
      ('先生', 'せんせい', 'teacher'),
      ('友達', 'ともだち', 'friend'),
    ]) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: Value(k), reading: r, meaning: m, jlptLevel: 'N5', frequencyRank: Value(rank++)));
    }
  });

  tearDown(() async {
    await app.close();
    await content.close();
  });

  /// Meets every word at [t0] (Good), returning the items by headword.
  Future<Map<String, StudyItem>> meetAll() async {
    final items = await session.buildQueue(cap: 100, now: t0);
    for (final i in items) {
      await session.grade(i, Rating.good, now: t0);
    }
    return {for (final i in await session.metItems()) i.headword: i};
  }

  group('MissLog', () {
    test('a Missed in a review within two weeks counts; older ones and other ratings do not', () async {
      final items = await meetAll();
      final day = const Duration(days: 1);
      await session.grade(items['食べる']!, Rating.again, now: t0.add(day * 3));
      await session.grade(items['学校']!, Rating.good, now: t0.add(day * 3));
      final misses = await log.recentMisses(now: t0.add(day * 10));
      expect(misses, {MissLog.keyOf(items['食べる']!)});
      expect(await log.recentMisses(now: t0.add(day * 18)), isEmpty, reason: 'more than 14 days later');
    });

    test('wrong quiz answers count too, once each, and age out', () async {
      final items = await meetAll();
      await log.recordQuizMiss(items['飲む']!, now: t0);
      await log.recordQuizMiss(items['飲む']!, now: t0.add(const Duration(hours: 1)));
      await log.recordQuizMiss(items['見る']!, now: t0.add(const Duration(days: 1)));
      expect(await log.recentMisses(now: t0.add(const Duration(days: 2))),
          {MissLog.keyOf(items['飲む']!), MissLog.keyOf(items['見る']!)});
      expect(await log.recentMisses(now: t0.add(const Duration(days: 30))), isEmpty);
    });

    test('keeps at most the newest ${MissLog.maxQuizMisses} quiz misses', () async {
      StudyItem fake(int id) => StudyItem(
            kind: ContentKind.vocab,
            contentId: id,
            headword: '語$id',
            reading: 'ご',
            meaning: 'word',
            isNew: false,
            state: CardState.fresh(),
            kanjiBreakdown: const [],
          );
      for (var i = 0; i < MissLog.maxQuizMisses + 20; i++) {
        await log.recordQuizMiss(fake(i), now: t0.add(Duration(minutes: i)));
      }
      final misses = await log.recentMisses(now: t0.add(const Duration(days: 1)));
      expect(misses, hasLength(MissLog.maxQuizMisses));
      expect(misses, isNot(contains('vocab:0')), reason: 'the oldest were dropped');
      expect(misses, contains('vocab:${MissLog.maxQuizMisses + 19}'));
    });

    test('a corrupted list is ignored, not a crash', () async {
      await SettingsStore(app).set('quiz.misses', 'not json');
      expect(await log.recentMisses(now: t0), isEmpty);
      final items = await meetAll();
      await log.recordQuizMiss(items['食べる']!, now: t0);
      expect(await log.recentMisses(now: t0), {MissLog.keyOf(items['食べる']!)});
    });
  });

  group('quiz modes', () {
    QuizBuilder builder() => QuizBuilder(session: session, content: content, random: Random(3));

    test('My misses asks only about missed words (wrong options can be any)', () async {
      final items = await meetAll();
      final missed = {MissLog.keyOf(items['食べる']!), MissLog.keyOf(items['学校']!)};
      final round = await builder().buildRound(mode: QuizMode.misses, misses: missed);
      expect(round, isNotEmpty);
      for (final q in round) {
        expect(missed, contains(MissLog.keyOf(q.item!)), reason: q.prompt);
        expect(q.kind, isNot(QuestionKind.register));
      }
    });

    test('My misses with nothing missed is empty', () async {
      await meetAll();
      expect(await builder().buildRound(mode: QuizMode.misses), isEmpty);
    });

    test('My added words asks only about words added from the Dictionary', () async {
      await meetAll();
      final id = await app.into(app.userWords).insert(
            UserWordsCompanion.insert(entryId: 1, headword: '抹茶', reading: 'まっちゃ', meaning: 'matcha'));
      expect(await builder().buildRound(mode: QuizMode.added), isEmpty, reason: 'added but not yet reviewed');

      final item = (await session.buildQueue(cap: 100, now: t0.add(const Duration(days: 40))))
          .firstWhere((i) => i.kind == ContentKind.user && i.contentId == id);
      await session.grade(item, Rating.good, now: t0.add(const Duration(days: 40)));
      final round = await builder().buildRound(mode: QuizMode.added);
      expect(round, isNotEmpty);
      expect(round.every((q) => q.item!.kind == ContentKind.user), isTrue);
    });
  });
}

