import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/quiz.dart';
import 'package:kotoba/data/study_session.dart';

void main() {
  late Directory tmp;
  late DictionaryDatabase dict;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_quiz_test');
    final file = File('${tmp.path}/dictionary.sqlite');
    final sentences = File('${tmp.path}/sentences.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), file);
    await DictionaryDatabase.inflate(File('assets/seed/sentences.sqlite.gz').openRead(), sentences);
    dict = DictionaryDatabase.openFile(file.path, sentencesPath: sentences.path);
  });

  tearDownAll(() {
    dict.close();
    tmp.deleteSync(recursive: true);
  });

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
    var rank = 1;
    for (final (kanji, reading, meaning) in words) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: Value(kanji),
            reading: reading,
            meaning: meaning,
            jlptLevel: 'N5',
            frequencyRank: Value(rank++),
          ));
    }
    for (final (ch, meanings) in [('食', 'eat, food'), ('学', 'study, learning'), ('水', 'water'), ('火', 'fire'), ('日', 'day, sun')]) {
      await content.into(content.kanji).insert(KanjiCompanion.insert(
            character: ch,
            meanings: meanings,
            onyomi: 'on',
            kunyomi: 'kun',
            jlptLevel: 'N5',
            components: '',
          ));
    }
  });

  tearDown(() async {
    await content.close();
    await app.close();
  });

  /// Meets (grades once) everything in the deck, so it's all quiz material.
  Future<void> meetEverything() async {
    final t = DateTime(2026, 3, 1, 9);
    for (final item in await session.buildQueue(cap: 100, now: t)) {
      await session.grade(item, Rating.good, now: t);
    }
  }

  QuizBuilder builder({int seed = 1, bool withDictionary = true}) => QuizBuilder(
        session: session,
        content: content,
        dictionary: withDictionary ? dict : null,
        random: Random(seed),
      );

  group('readingLookalikes', () {
    test('the mistakes learners make, never the reading itself', () {
      expect(readingLookalikes('がっこう').keys, containsAll(['がこう', 'がっこ']));
      expect(readingLookalikes('こうこう').keys, contains('ここう'));
      expect(readingLookalikes('かんじ').keys, contains('がんじ'));
      expect(readingLookalikes('きょう').keys, contains('きよう'));
      expect(readingLookalikes('いく').keys, contains('いっく'));
      for (final r in ['がっこう', 'こうこう', 'かんじ', 'きょう', 'たべる', 'せんせい']) {
        expect(readingLookalikes(r).keys, isNot(contains(r)), reason: r);
      }
    });

    test('each lookalike says what is wrong with it', () {
      final l = readingLookalikes('がっこう');
      expect(l['がこう'], contains('small っ'));
      expect(l['がっこ'], contains('long vowel'));
      expect(l['かっこう'], 'It is が here, not か');
      expect(readingLookalikes('きょう')['きよう'], contains('Small ょ'));
    });
  });

  test('no round until you have met some words', () async {
    expect(await builder().buildRound(), isEmpty);
  });

  test('a round is 10 questions of 4 distinct options with the right answer marked', () async {
    await meetEverything();
    for (var seed = 0; seed < 10; seed++) {
      final round = await builder(seed: seed).buildRound();
      expect(round.length, QuizBuilder.roundSize, reason: 'seed $seed');
      for (final q in round) {
        expect(q.options.length, 4, reason: q.prompt);
        expect(q.options.toSet().length, 4, reason: '${q.prompt}: ${q.options}');
        expect(q.answer, inInclusiveRange(0, 3));
        expect(q.explanations.length, 4);
        for (var i = 0; i < 4; i++) {
          if (i != q.answer) expect(q.explanations[i], isNotEmpty, reason: 'every wrong option says what it is: ${q.prompt} ${q.options[i]}');
        }
      }
    }
  });

  test('meaning, word and reading questions are about the card, answered correctly', () async {
    await meetEverything();
    final round = await builder(seed: 3).buildRound();
    for (final q in round) {
      final item = q.item;
      switch (q.kind) {
        case QuestionKind.meaning:
          expect(q.prompt, item!.headword);
          expect(q.correctOption, item.kind == ContentKind.kanji ? isNotEmpty : item.meaning);
        case QuestionKind.word:
          expect(q.correctOption, item!.headword);
        case QuestionKind.reading:
          expect(q.prompt, item!.headword);
          expect(q.correctOption, item.reading);
        case QuestionKind.sentence:
        case QuestionKind.register:
          break;
      }
    }
  });

  test('the same card never gets the same kind of question twice in a round', () async {
    await meetEverything();
    final round = await builder(seed: 5).buildRound();
    final keys = [
      for (final q in round)
        if (q.item != null) '${q.item!.contentTypeLabel}:${q.item!.contentId}:${q.kind}',
    ];
    expect(keys.toSet().length, keys.length);
  });

  test('kanji cards only get meaning and word questions', () async {
    await meetEverything();
    for (var seed = 0; seed < 5; seed++) {
      for (final q in await builder(seed: seed).buildRound()) {
        if (q.item?.kind == ContentKind.kanji) {
          expect(q.kind, anyOf(QuestionKind.meaning, QuestionKind.word));
        }
      }
    }
  });

  test('without the dictionary there are no sentence or register questions', () async {
    await meetEverything();
    for (var seed = 0; seed < 5; seed++) {
      final kinds = (await builder(seed: seed, withDictionary: false).buildRound()).map((q) => q.kind);
      expect(kinds, isNot(contains(QuestionKind.sentence)));
      expect(kinds, isNot(contains(QuestionKind.register)));
    }
  });

  test('a tiny collection still gets full rounds (cards repeat with other questions)', () async {
    final t = DateTime(2026, 3, 1, 9);
    for (final item in (await session.buildQueue(cap: 2, now: t))) {
      await session.grade(item, Rating.good, now: t);
    }
    final round = await builder().buildRound();
    expect(round.length, greaterThanOrEqualTo(4));
    for (final q in round) {
      expect(q.options.toSet().length, 4);
    }
  });

  group('with the dictionary', () {
    Future<List<QuizQuestion>> manyRounds() async {
      await meetEverything();
      return [for (var seed = 0; seed < 15; seed++) ...await builder(seed: seed).buildRound()];
    }

    test('sentence questions blank the word in a real sentence, with its translation', () async {
      final sentences = (await manyRounds()).where((q) => q.kind == QuestionKind.sentence).toList();
      expect(sentences, isNotEmpty);
      for (final q in sentences) {
        expect(q.prompt, contains('＿＿'));
        expect(q.hint, isNotEmpty);
        expect(q.prompt.replaceFirst('＿＿', q.correctOption), isNot(contains('＿＿')));
        for (final wrong in q.options.where((o) => o != q.correctOption)) {
          expect(q.prompt, isNot(contains(wrong)), reason: 'a wrong option already in the sentence gives it away');
        }
      }
    });

    test('register questions: at most 2 a round, each option labelled, no card attached', () async {
      await meetEverything();
      var seen = 0;
      for (var seed = 0; seed < 15; seed++) {
        final registers = (await builder(seed: seed).buildRound()).where((q) => q.kind == QuestionKind.register).toList();
        expect(registers.length, lessThanOrEqualTo(QuizBuilder.maxRegisterQuestions));
        for (final q in registers) {
          seen++;
          expect(q.item, isNull, reason: 'the answer is not one of your cards');
          final answerId = dict.search(q.correctOption).firstWhere((h) => h.headword == q.correctOption).id;
          expect(dict.entry(answerId)!.common, isTrue, reason: 'answers are common words, not trivia');
          expect(q.explanations.every((n) => n != null), isTrue);
          final asked = q.prompt.toLowerCase();
          final correctNote = q.explanations[q.answer]!.toLowerCase().split(' ').first;
          expect(asked, contains(correctNote), reason: '${q.prompt} / ${q.explanations}');
          for (var i = 0; i < 4; i++) {
            if (i != q.answer) expect(q.explanations[i], isNot(q.explanations[q.answer]), reason: q.prompt);
          }
        }
      }
      expect(seen, greaterThan(0));
    });
  });

  group('pullForward (a quiz miss)', () {
    test('makes a card scheduled later due now, without logging a review', () async {
      final t0 = DateTime(2026, 3, 1, 9);
      final item = (await session.buildQueue(cap: 1, now: t0)).single;
      await session.grade(item, Rating.good, now: t0);
      final before = await app.select(app.reviewCards).getSingle();
      expect(before.due.isAfter(t0), isTrue);
      final logs = (await app.select(app.reviewLogs).get()).length;

      final met = (await session.metItems()).single;
      await session.pullForward(met, now: t0);

      final after = await app.select(app.reviewCards).getSingle();
      expect(after.due, t0);
      expect(after.stability, before.stability);
      expect(after.reps, before.reps);
      expect((await app.select(app.reviewLogs).get()).length, logs);
      expect((await session.buildQueue(cap: 5, now: t0)).first.isNew, isFalse, reason: 'it is due again');
    });

    test('leaves a card that is already due alone', () async {
      final t0 = DateTime(2026, 3, 1, 9);
      final item = (await session.buildQueue(cap: 1, now: t0)).single;
      await session.grade(item, Rating.good, now: t0);
      final due = (await app.select(app.reviewCards).getSingle()).due;

      await session.pullForward((await session.metItems()).single, now: due.add(const Duration(days: 3)));
      expect((await app.select(app.reviewCards).getSingle()).due, due);
    });
  });
}
