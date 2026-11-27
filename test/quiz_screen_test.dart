import 'dart:io';
import 'dart:math';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show ButtonStyleButton, Icons, MaterialApp, NavigationBar, OutlinedButton, Scaffold, Scrollable, ValueKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/quiz.dart';
import 'package:kotoba/data/quiz_hints.dart';
import 'package:kotoba/data/study_session.dart';
import 'package:kotoba/features/quiz/quiz_screen.dart';
import 'package:kotoba/main.dart';

/// Drives the Quiz tab at the test phone's 360dp width, against the real
/// dictionary (sentence and formal/casual questions need it).
void main() {
  late Directory tmp;
  late DictionaryDatabase dict;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_quiz_ui');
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
    ]) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: Value(kanji),
            reading: reading,
            meaning: meaning,
            jlptLevel: 'N5',
            frequencyRank: Value(rank++),
          ));
    }
  });

  /// Meets every word (graded Good just now, so none is due yet).
  Future<void> meetEverything() async {
    for (final item in await session.buildQueue(cap: 100)) {
      await session.grade(item, Rating.good);
    }
  }

  void phone(WidgetTester tester, {double textScale = 1.0}) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
  }

  /// The quiz on its own, with a fixed seed; returns the round it will ask
  /// (built the same way, so the test knows the answers).
  Future<List<QuizQuestion>> launchQuiz(WidgetTester tester, {int seed = 7, double textScale = 1.0}) async {
    phone(tester, textScale: textScale);
    final round = await tester.runAsync(() => QuizBuilder(
          session: session,
          content: content,
          dictionary: dict,
          random: Random(seed),
        ).buildRound());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: QuizScreen(contentDb: content, appDb: app, dictionaryLoader: () async => dict, random: Random(seed)),
      ),
    ));
    await tester.pumpAndSettle();
    return round!;
  }

  Future<void> start(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Start'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  Finder option(String text) => find.descendant(of: find.byType(OutlinedButton), matching: find.text(text));

  Future<void> answer(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(option(text), 150, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(option(text).first);
    await tester.pumpAndSettle();
    await tester.tap(option(text).first);
    await tester.pumpAndSettle();
  }

  Future<void> next(WidgetTester tester) async {
    final button = find.text('Next').evaluate().isNotEmpty ? find.text('Next') : find.text('See results');
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  testWidgets('with no words met yet it says to do a review first', (tester) async {
    await launchQuiz(tester);
    await start(tester);
    expect(find.text('Not enough words for this yet'), findsOneWidget);
  });

  testWidgets('a full round answered right ends at 10 / 10', (tester) async {
    await tester.runAsync(meetEverything);
    final round = await launchQuiz(tester);
    expect(round.length, 10);
    await start(tester);

    for (var i = 0; i < round.length; i++) {
      expect(find.text('${i + 1} / 10'), findsOneWidget);
      expect(find.text(round[i].prompt), findsOneWidget);
      await answer(tester, round[i].correctOption);
      expect(find.text('Right!'), findsOneWidget);
      await next(tester);
    }
    expect(find.text('10 / 10'), findsOneWidget);
    expect(find.text('All right. Nice.'), findsOneWidget);
  });

  testWidgets('a miss is marked, listed at the end, and brings the card back into reviews', (tester) async {
    await tester.runAsync(meetEverything);
    final round = await launchQuiz(tester);
    final first = round.indexWhere((q) => q.item != null);
    expect(first, 0, reason: 'the test misses the first question, which should be about a card');
    final q = round.first;
    await start(tester);

    final wrong = q.options.firstWhere((o) => o != q.correctOption);
    await answer(tester, wrong);
    expect(find.textContaining('Not quite'), findsOneWidget);
    expect(find.textContaining('come back in your reviews'), findsOneWidget);

    // Due now (it was days away).
    final card = await tester.runAsync(() => (app.select(app.reviewCards)
          ..where((c) => c.contentType.equals(q.item!.contentTypeLabel) & c.contentId.equals(q.item!.contentId)))
        .getSingle());
    expect(card!.due.isAfter(DateTime.now()), isFalse);

    for (var i = 1; i < round.length; i++) {
      await next(tester);
      await answer(tester, round[i].correctOption);
    }
    await next(tester);
    expect(find.text('9 / 10'), findsOneWidget);
    expect(find.text('TO LOOK AT AGAIN'), findsOneWidget);
    expect(find.text(q.takeaway), findsOneWidget);
  });

  testWidgets('the close button ends the round; Another round starts a new one', (tester) async {
    await tester.runAsync(meetEverything);
    await launchQuiz(tester);
    await start(tester);
    expect(find.text('1 / 10'), findsOneWidget);

    await tester.tap(find.byTooltip('End quiz'));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
  });

  testWidgets('a round fits at 2x text on a small screen', (tester) async {
    await tester.runAsync(meetEverything);
    final round = await launchQuiz(tester, textScale: 2.0);
    await start(tester);
    for (var i = 0; i < round.length; i++) {
      await answer(tester, round[i].options[(round[i].answer + 1) % 4]); // wrong: shows the most
      await next(tester);
    }
    expect(find.text('0 / 10'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Another round'), 200, scrollable: find.byType(Scrollable).last);
    await tester.ensureVisible(find.text('Another round'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Another round'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    expect(find.text('1 / 10'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('hints', () {
    final hintButton = find.byKey(const ValueKey('quiz-hint'));
    Finder hintCount(String n) => find.descendant(of: hintButton, matching: find.text(n));
    List<OutlinedButton> crossedOut(WidgetTester tester) => tester
        .widgetList<OutlinedButton>(find.byType(OutlinedButton))
        .where((b) => b.onPressed == null)
        .toList();

    Future<void> tapHint(WidgetTester tester) async {
      await tester.tap(hintButton);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
    }

    testWidgets('the start screen says how many you have', (tester) async {
      await tester.runAsync(meetEverything);
      await launchQuiz(tester);
      expect(find.textContaining('3 of 3 hints'), findsOneWidget);
      expect(find.byIcon(Icons.lightbulb_outline), findsOneWidget);
    });

    testWidgets('a hint crosses out a wrong answer, never the right one, at most two per question', (tester) async {
      await tester.runAsync(meetEverything);
      final round = await launchQuiz(tester);
      await start(tester);

      await tapHint(tester);
      expect(crossedOut(tester).length, 1);
      expect(hintCount('2'), findsOneWidget, reason: 'the counter went down');
      // The crossed-out option explains itself (and only that one, so far).
      final q0 = round.first;
      final shown = [
        for (var i = 0; i < 4; i++)
          if (i != q0.answer && find.text(q0.explanations[i]!).evaluate().isNotEmpty) i,
      ];
      expect(shown, hasLength(1));

      await tapHint(tester);
      expect(crossedOut(tester).length, 2);
      // The right answer is still there to pick.
      final right = tester.widget<OutlinedButton>(
        find.ancestor(of: option(round.first.correctOption), matching: find.byType(OutlinedButton)),
      );
      expect(right.onPressed, isNotNull);

      // No third hint on this question.
      expect(tester.widget<ButtonStyleButton>(hintButton).onPressed, isNull);

      await answer(tester, round.first.correctOption);
      expect(find.text('Right!'), findsOneWidget);
    });

    testWidgets('with none left it says when the next one comes', (tester) async {
      await tester.runAsync(meetEverything);
      final round = await launchQuiz(tester);
      await start(tester);
      await tapHint(tester);
      await tapHint(tester);
      await answer(tester, round[0].correctOption);
      await next(tester);
      await tapHint(tester); // the third and last
      expect(hintCount('0'), findsOneWidget);

      await tapHint(tester);
      expect(find.textContaining('No hints left'), findsOneWidget);
      expect(find.textContaining('Next one in 15 min'), findsOneWidget);
      expect(crossedOut(tester).length, 1, reason: 'nothing more was crossed out');
    });

    testWidgets('hints are remembered across rounds (and app restarts)', (tester) async {
      await tester.runAsync(meetEverything);
      await tester.runAsync(() => QuizHints(app).spend());
      await launchQuiz(tester);
      expect(find.textContaining('2 of 3 hints'), findsOneWidget);
      expect(find.textContaining('Next one in 15 min'), findsOneWidget);
    });
  });

  testWidgets('in the app: a Quiz tab, and Home re-reads its counts when you come back', (tester) async {
    await tester.runAsync(meetEverything);
    phone(tester);
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app, dictionaryLoader: () async => dict));
    await tester.pumpAndSettle();
    expect(find.text('now'), findsNothing, reason: 'nothing due yet');

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Quiz')));
    await tester.pumpAndSettle();
    expect(find.text('Quick quiz'), findsOneWidget);

    // A quiz miss (simulated directly) makes one card due...
    await tester.runAsync(() async => session.pullForward((await session.metItems()).first));

    // ...and Home shows it on return.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Home')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
    // (Home shows "Done for today" after a session, so the due card shows as
    // the next review being now.)
    expect(find.text('now'), findsOneWidget);
  });
}
