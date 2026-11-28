import 'dart:io';
import 'dart:math';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp, OutlinedButton, Scaffold, Scrollable, SizedBox, TextField, ValueKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/miss_log.dart';
import 'package:kotoba/data/quiz.dart';
import 'package:kotoba/data/quiz_formats.dart';
import 'package:kotoba/data/settings_store.dart';
import 'package:kotoba/data/study_session.dart';
import 'package:kotoba/features/quiz/quiz_screen.dart';

/// The quiz modes, driven through the Quiz screen at 360dp.
void main() {
  late Directory tmp;
  late DictionaryDatabase dict;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_quiz_modes');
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
  const seed = 11;

  setUp(() async {
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    app = AppDatabase.forTesting(NativeDatabase.memory());
    session = StudySession(content: content, app: app);
    var rank = 1;
    for (final (kanji, reading, meaning) in const [
      ('食べる', 'たべる', 'to eat'),
      ('学校', 'がっこう', 'school'),
      ('飲む', 'のむ', 'to drink'),
      ('見る', 'みる', 'to see'),
      ('先生', 'せんせい', 'teacher'),
      ('言う', 'いう', 'to say'),
      ('友達', 'ともだち', 'friend'),
      ('時間', 'じかん', 'time'),
      ('大きい', 'おおきい', 'big'),
      ('猫', 'ねこ', 'cat'),
      ('水', 'みず', 'water'),
      ('行く', 'いく', 'to go'),
    ]) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: Value(kanji),
            reading: reading,
            meaning: meaning,
            jlptLevel: 'N5',
            frequencyRank: Value(rank++),
          ));
    }
    for (final item in await session.buildQueue(cap: 100)) {
      await session.grade(item, Rating.good);
    }
  });

  /// The screen and the test build from the same seed, so the test knows
  /// what the round holds.
  (QuizBuilder, QuizFormats) engines() {
    final r = Random(seed);
    final b = QuizBuilder(session: session, content: content, dictionary: dict, random: r);
    return (b, QuizFormats(b, random: r));
  }

  Future<void> launch(WidgetTester tester, {double textScale = 1.0}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuizScreen(contentDb: content, appDb: app, dictionaryLoader: () async => dict, random: Random(seed)),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    final f = find.text(text);
    await tester.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await settle(tester);
  }

  Future<void> startMode(WidgetTester tester, QuizMode mode) async {
    await tapText(tester, mode.label);
    await tester.tap(find.text('Start'));
    await settle(tester);
  }

  Finder tile(String text) => find.descendant(of: find.byType(OutlinedButton), matching: find.text(text));

  Future<void> tapTile(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(tile(text), 120, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(tile(text));
    await tester.pumpAndSettle();
    await tester.tap(tile(text));
    await tester.pumpAndSettle();
  }

  group('the mode picker', () {
    testWidgets('offers all six modes and remembers your choice', (tester) async {
      await launch(tester);
      for (final m in QuizMode.values) {
        await tester.scrollUntilVisible(find.text(m.label), 100, scrollable: find.byType(Scrollable).first);
        expect(find.text(m.label), findsOneWidget, reason: m.label);
      }
      await tapText(tester, 'Typing');
      expect(await tester.runAsync(() => SettingsStore(app).get('quiz.mode')), 'typing');

      // A fresh screen (as after a restart) comes back on Typing.
      await tester.pumpWidget(const SizedBox());
      await launch(tester);
      await tester.tap(find.text('Start'));
      await settle(tester);
      expect(find.text('HOW IS THIS READ?'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });
  });

  testWidgets('Multiple choice asks only meanings, words and readings', (tester) async {
    final round = await tester.runAsync(() => engines().$1.buildRound(mode: QuizMode.multipleChoice));
    expect(round!.map((q) => q.kind).toSet(), everyElement(isIn({QuestionKind.meaning, QuestionKind.word, QuestionKind.reading})));
    await launch(tester);
    await startMode(tester, QuizMode.multipleChoice);
    expect(find.text(round.first.prompt), findsOneWidget);
  });

  testWidgets('Fill the gap asks only sentence questions', (tester) async {
    final round = await tester.runAsync(() => engines().$1.buildRound(mode: QuizMode.fillGap));
    expect(round, isNotEmpty);
    expect(round!.every((q) => q.kind == QuestionKind.sentence), isTrue);
    await launch(tester);
    await startMode(tester, QuizMode.fillGap);
    expect(find.text('WHICH WORD FILLS THE GAP?'), findsOneWidget);
  });

  testWidgets('Formal or casual asks only register questions, more than the mixed cap', (tester) async {
    final round = await tester.runAsync(() => engines().$1.buildRound(mode: QuizMode.register));
    expect(round!.every((q) => q.kind == QuestionKind.register), isTrue);
    expect(round.length, greaterThan(QuizBuilder.maxRegisterQuestions));
  });

  testWidgets('a wrong answer in the quiz shows up in My misses', (tester) async {
    final round = await tester.runAsync(() => engines().$1.buildRound(mode: QuizMode.multipleChoice));
    final q = round!.first;
    await launch(tester);
    await startMode(tester, QuizMode.multipleChoice);
    await tapTile(tester, q.options.firstWhere((o) => o != q.correctOption));
    await settle(tester);
    final misses = await tester.runAsync(() => MissLog(app).recentMisses());
    expect(misses, contains(MissLog.keyOf(q.item!)));

    // And the My misses mode now has a round about it.
    await tester.tap(find.byTooltip('End quiz'));
    await settle(tester);
    await startMode(tester, QuizMode.misses);
    // One missed word: a short round, one question of each kind about it.
    expect(find.textContaining(RegExp(r'^1 / [1-4]$')), findsOneWidget);
    expect(find.text('Not enough words for this yet'), findsNothing);
  });

  group('matching', () {
    testWidgets('matching every pair on both boards ends at 10 / 10', (tester) async {
      final boards = (await tester.runAsync(() => engines().$2.matchingRound()))!;
      await launch(tester);
      await startMode(tester, QuizMode.matching);

      for (final b in boards) {
        expect(find.text(b.instruction.toUpperCase()), findsOneWidget);
        for (final p in b.pairs) {
          await tapTile(tester, p.left);
          await tapTile(tester, p.right);
        }
        await tester.tap(find.text(b == boards.last ? 'See results' : 'Next board'));
        await settle(tester);
      }
      expect(find.text('10 / 10'), findsOneWidget);
    });

    testWidgets('a wrong pair is a miss for that word and brings its card back', (tester) async {
      final boards = (await tester.runAsync(() => engines().$2.matchingRound()))!;
      final b = boards.first;
      await launch(tester);
      await startMode(tester, QuizMode.matching);

      await tapTile(tester, b.pairs[0].left);
      await tapTile(tester, b.pairs[1].right);
      expect(find.textContaining("doesn't go with"), findsOneWidget);
      final card = await tester.runAsync(() => (app.select(app.reviewCards)
            ..where((c) => c.contentType.equals('vocab') & c.contentId.equals(b.pairs[0].item.contentId)))
          .getSingle());
      expect(card!.due.isAfter(DateTime.now()), isFalse, reason: 'due now');

      // Finish everything correctly; the summary lists the one miss.
      for (final board in boards) {
        for (final p in board.pairs) {
          await tapTile(tester, p.left);
          await tapTile(tester, p.right);
        }
        await tester.tap(find.text(board == boards.last ? 'See results' : 'Next board'));
        await settle(tester);
      }
      expect(find.text('9 / 10'), findsOneWidget);
      expect(find.text(b.pairs[0].takeaway), findsOneWidget);
    });

    testWidgets('a hint matches a pair for you and says why they go together', (tester) async {
      final boards = (await tester.runAsync(() => engines().$2.matchingRound()))!;
      await launch(tester);
      await startMode(tester, QuizMode.matching);

      await tester.tap(find.byKey(const ValueKey('quiz-hint')));
      await settle(tester);
      final revealed = boards.first.pairs.first;
      expect(find.text(revealed.takeaway), findsOneWidget);
      final left = tester.widget<OutlinedButton>(find.ancestor(of: tile(revealed.left), matching: find.byType(OutlinedButton)));
      expect(left.onPressed, isNull, reason: 'already matched');
    });

    testWidgets('fits at 2x text on a small screen', (tester) async {
      final boards = (await tester.runAsync(() => engines().$2.matchingRound()))!;
      await launch(tester, textScale: 2.0);
      await startMode(tester, QuizMode.matching);
      for (final p in boards.first.pairs) {
        await tapTile(tester, p.left);
        await tapTile(tester, p.right);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('typing', () {
    Future<void> type(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Check'));
      await settle(tester);
    }

    testWidgets('typing the reading in romaji is right; the kana shows as you type', (tester) async {
      final round = (await tester.runAsync(() => engines().$2.typingRound()))!;
      await launch(tester);
      await startMode(tester, QuizMode.typing);

      expect(find.text(round.first.prompt), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'gakkou');
      await tester.pumpAndSettle();
      expect(find.text('がっこう'), findsOneWidget, reason: 'live kana preview');

      await type(tester, round.first.answer);
      expect(find.text('Right!'), findsOneWidget);
    });

    testWidgets('a near miss says what was wrong and brings the card back', (tester) async {
      final round = (await tester.runAsync(() => engines().$2.typingRound()))!;
      final q = round.first;
      final (slip, why) = readingLookalikes(q.answer).entries.map((e) => (e.key, e.value)).first;
      await launch(tester);
      await startMode(tester, QuizMode.typing);

      await type(tester, slip);
      expect(find.textContaining('Not quite'), findsOneWidget);
      expect(find.text(why), findsOneWidget);
      final card = await tester.runAsync(() => (app.select(app.reviewCards)
            ..where((c) => c.contentType.equals('vocab') & c.contentId.equals(q.item.contentId)))
          .getSingle());
      expect(card!.due.isAfter(DateTime.now()), isFalse);
    });

    testWidgets('a hint gives away the first sound', (tester) async {
      final round = (await tester.runAsync(() => engines().$2.typingRound()))!;
      await launch(tester);
      await startMode(tester, QuizMode.typing);
      await tester.tap(find.byKey(const ValueKey('quiz-hint')));
      await settle(tester);
      expect(find.text('Starts with ${round.first.answer.substring(0, 1)}…'), findsOneWidget);
    });

    testWidgets('a whole round, at 2x text, ends in the summary', (tester) async {
      final round = (await tester.runAsync(() => engines().$2.typingRound()))!;
      await launch(tester, textScale: 2.0);
      await startMode(tester, QuizMode.typing);
      for (var i = 0; i < round.length; i++) {
        await type(tester, round[i].answer);
        final next = find.text(i + 1 == round.length ? 'See results' : 'Next');
        await tester.ensureVisible(next);
        await tester.tap(next);
        await settle(tester);
      }
      expect(find.text('${round.length} / ${round.length}'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
