import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/quiz.dart';
import 'package:kotoba/data/quiz_formats.dart';
import 'package:kotoba/data/study_session.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late ContentDatabase content;
  late AppDatabase app;
  late StudySession session;

  const words = [
    ('食べる', 'たべる', 'to eat'),
    ('学校', 'がっこう', 'school'),
    ('飲む', 'のむ', 'to drink'),
    ('見る', 'みる', 'to see'),
    ('行く', 'いく', 'to go'),
    ('大きい', 'おおきい', 'big'),
    ('猫', 'ねこ', 'cat'),
    ('先生', 'せんせい', 'teacher'),
    ('言う', 'いう', 'to say'),
    ('水', 'みず', 'water'),
    ('友達', 'ともだち', 'friend'),
    ('時間', 'じかん', 'time'),
  ];

  setUp(() async {
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    app = AppDatabase.forTesting(NativeDatabase.memory());
    session = StudySession(content: content, app: app);
  });

  tearDown(() async {
    await content.close();
    await app.close();
  });

  Future<void> meet(Iterable<(String, String, String)> list) async {
    var rank = 1;
    for (final (kanji, reading, meaning) in list) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: kanji == reading ? const Value.absent() : Value(kanji),
            reading: reading,
            meaning: meaning,
            jlptLevel: 'N5',
            frequencyRank: Value(rank++),
          ));
    }
    final t = DateTime(2026, 3, 1, 9);
    for (final item in await session.buildQueue(cap: 100, now: t)) {
      await session.grade(item, Rating.good, now: t);
    }
  }

  QuizFormats formats({int seed = 1}) =>
      QuizFormats(QuizBuilder(session: session, content: content, random: Random(seed)), random: Random(seed));

  group('matching', () {
    test('two boards of five pairs: meanings, then readings', () async {
      await meet(words);
      final boards = await formats().matchingRound();
      expect(boards, hasLength(2));
      expect(boards[0].instruction, contains('meaning'));
      expect(boards[1].instruction, contains('reading'));
      for (final b in boards) {
        expect(b.pairs, hasLength(QuizFormats.pairsPerBoard));
        expect(b.pairs.map((p) => p.left).toSet(), hasLength(5), reason: 'no duplicate words');
        expect(b.pairs.map((p) => p.right).toSet(), hasLength(5), reason: 'no duplicate answers');
        expect(b.rightOrder.toSet(), {0, 1, 2, 3, 4});
      }
      for (final p in boards[0].pairs) {
        expect(p.right, p.item.meaning);
      }
      for (final p in boards[1].pairs) {
        expect(p.right, p.item.reading);
        expect(p.left, isNot(p.right));
      }
      final onBoth = boards[0].pairs.map((p) => p.left).toSet().intersection(boards[1].pairs.map((p) => p.left).toSet());
      expect(onBoth, isEmpty, reason: 'with enough words, ten different ones');
    });

    test('a small collection still gets boards (words may repeat across them)', () async {
      await meet(words.take(4));
      final boards = await formats().matchingRound();
      expect(boards, isNotEmpty);
      expect(boards.first.pairs.length, inInclusiveRange(QuizFormats.minPairs, 4));
    });

    test('too few words for a board: none', () async {
      await meet(words.take(2));
      expect(await formats().matchingRound(), isEmpty);
    });

    test('two words with the same meaning never share a board', () async {
      await meet([...words.take(4), ('食う', 'くう', 'to eat')]);
      final boards = await formats().matchingRound();
      for (final b in boards) {
        expect(b.pairs.map((p) => p.right.toLowerCase()).toSet().length, b.pairs.length);
      }
    });
  });

  group('typing', () {
    test('only words written with kanji, each once', () async {
      await meet([...words, ('これ', 'これ', 'this')]);
      final round = await formats().typingRound();
      expect(round, hasLength(10));
      expect(round.map((q) => q.prompt).toSet(), hasLength(10));
      for (final q in round) {
        expect(q.prompt, isNot(q.answer));
      }
      expect(round.map((q) => q.prompt), isNot(contains('これ')));
    });

    test('accepts kana, katakana and romaji, ignoring case and spaces', () {
      final q = TypingQuestion(item: _dummy, answer: 'がっこう');
      for (final ok in ['がっこう', 'ガッコウ', 'gakkou', 'GAKKOU', ' gakkou ', 'gak kou']) {
        expect(q.accepts(ok), isTrue, reason: ok);
      }
      for (final bad in ['がこう', 'gakou', 'school', '', '学校']) {
        expect(q.accepts(bad), isFalse, reason: bad);
      }
    });

    test('a recognisable slip says what was wrong', () {
      final q = TypingQuestion(item: _dummy, answer: 'がっこう');
      expect(q.whyWrong('gakou'), contains('small っ'));
      expect(q.whyWrong('がっこ'), contains('long vowel'));
      expect(q.whyWrong('ねこ'), isNull, reason: 'not a near miss, nothing specific to say');
      expect(q.whyWrong('gakkou'), isNull, reason: 'right');
    });

    test('nothing to type before any kanji word is met', () async {
      await meet([('これ', 'これ', 'this')]);
      expect(await formats().typingRound(), isEmpty);
    });
  });
}

final _dummy = StudyItem(
  kind: ContentKind.vocab,
  contentId: 1,
  headword: '学校',
  reading: 'がっこう',
  meaning: 'school',
  isNew: false,
  state: CardState.fresh(),
  kanjiBreakdown: const [],
);
