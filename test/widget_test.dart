import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show FilledButton;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/main.dart';

Future<(ContentDatabase, AppDatabase)> _seededDatabases() async {
  final content = ContentDatabase.forTesting(NativeDatabase.memory());
  final app = AppDatabase.forTesting(NativeDatabase.memory());

  await content.into(content.kanji).insert(
        KanjiCompanion.insert(
          character: '日',
          meanings: 'day, sun',
          onyomi: 'ニチ',
          kunyomi: 'ひ',
          jlptLevel: 'N5',
          components: '',
        ),
      );
  await content.into(content.vocab).insert(
        VocabCompanion.insert(
          kanjiForm: const Value('日'),
          reading: 'ひ',
          meaning: 'day',
          jlptLevel: 'N5',
        ),
      );

  return (content, app);
}

/// The app opens on Home; launch it and tap through to the review session.
Future<void> _startSession(WidgetTester tester, ContentDatabase content, AppDatabase app) async {
  await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
  await tester.pumpAndSettle();
  await tester.tap(find.text("Start today's session"));
  await tester.pumpAndSettle();
}

/// The seeded word's learn walkthrough is 2 steps (word, then its one
/// kanji) -- taps "Next" until "Start reviewing" appears, then taps that.
Future<void> _finishLearnFlow(WidgetTester tester) async {
  while (find.text('Start reviewing').evaluate().isEmpty) {
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Start reviewing'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('walkthrough kanji step wraps long readings + romaji at phone width', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final content = ContentDatabase.forTesting(NativeDatabase.memory());
    final app = AppDatabase.forTesting(NativeDatabase.memory());
    await content.into(content.kanji).insert(
          KanjiCompanion.insert(
            character: '安',
            meanings: 'relax, cheap, low, quiet, rested, contented, peaceful',
            onyomi: 'アン',
            kunyomi: 'やす.い, やす.まる, やす, やす.らか',
            jlptLevel: 'N5',
            components: '',
          ),
        );
    await content.into(content.vocab).insert(
          VocabCompanion.insert(
            kanjiForm: const Value('安'),
            reading: 'あん',
            meaning: 'cheap',
            jlptLevel: 'N5',
          ),
        );

    await _startSession(tester, content, app);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();

    final size = tester.getSize(find.text('an / yasu.i, yasu.maru, yasu, yasu.raka'));
    expect(size.width, lessThanOrEqualTo(360 - 64), reason: 'must respect side padding');
    expect(size.height, greaterThan(30), reason: 'must wrap to 2+ lines, not clip');

    // The primary button hugs the right edge (screen 360 - 20 padding). Found
    // on a real device: a Spacer + Flexible combo had stranded it mid-row.
    expect(tester.getTopRight(find.byType(FilledButton)).dx, closeTo(340, 1));
  });

  group('tapping a component in the walkthrough', () {
    Future<void> openKanjiStep(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final content = ContentDatabase.forTesting(NativeDatabase.memory());
      final app = AppDatabase.forTesting(NativeDatabase.memory());
      await content.into(content.kanji).insert(
            KanjiCompanion.insert(
              character: '間',
              meanings: 'interval, space',
              onyomi: 'カン',
              kunyomi: 'あいだ',
              jlptLevel: 'N5',
              components: '[{"c":"日","m":"day","on":"ニチ, ジツ","kun":"ひ"},'
                  '{"c":"⺅","m":"person","on":"","kun":""}]',
            ),
          );
      await content.into(content.vocab).insert(
            VocabCompanion.insert(
              kanjiForm: const Value('間'),
              reading: 'あいだ',
              meaning: 'between',
              jlptLevel: 'N5',
            ),
          );

      await _startSession(tester, content, app);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }

    testWidgets('a component with readings shows hiragana, katakana and romaji', (tester) async {
      await openKanjiStep(tester);
      expect(find.text('HIRAGANA'), findsNothing);

      await tester.tap(find.text('日'));
      await tester.pumpAndSettle();

      expect(find.text('day'), findsWidgets);
      expect(find.text('HIRAGANA'), findsOneWidget);
      expect(find.text('にち, じつ / ひ'), findsOneWidget);
      expect(find.text('KATAKANA'), findsOneWidget);
      expect(find.text('ニチ, ジツ / ヒ'), findsOneWidget);
      expect(find.text('ROMAJI'), findsOneWidget);
      expect(find.text('nichi, jitsu / hi'), findsOneWidget);
    });

    testWidgets('Close returns to the same walkthrough step', (tester) async {
      await openKanjiStep(tester);
      await tester.tap(find.text('日'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();

      expect(find.text('HIRAGANA'), findsNothing);
      expect(find.text('Start reviewing'), findsOneWidget, reason: 'still on the last step');
      expect(find.text('Kanji 1 of 1 in 間'), findsOneWidget);
    });

    testWidgets('tapping outside the sheet also dismisses it', (tester) async {
      await openKanjiStep(tester);
      await tester.tap(find.text('日'));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(180, 40));
      await tester.pumpAndSettle();

      expect(find.text('HIRAGANA'), findsNothing);
      expect(find.text('Start reviewing'), findsOneWidget);
    });

    testWidgets('a bare radical shape says it has no reading', (tester) async {
      await openKanjiStep(tester);
      await tester.tap(find.text('⺅'));
      await tester.pumpAndSettle();

      expect(find.text('person'), findsWidgets);
      expect(find.textContaining('has no reading'), findsOneWidget);
      expect(find.text('HIRAGANA'), findsNothing);
    });
  });

  testWidgets('long kanji gloss wraps in full on a phone-width screen', (tester) async {
    // Found on a real device: 安's gloss list wrapped to a second line that a
    // fixed 24px box clipped ("peaceful" was cut off).
    const longMeaning = 'relax, cheap, low, quiet, rested, contented, peaceful';
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final content = ContentDatabase.forTesting(NativeDatabase.memory());
    final app = AppDatabase.forTesting(NativeDatabase.memory());
    await content.into(content.kanji).insert(
          KanjiCompanion.insert(
            character: '安',
            meanings: longMeaning,
            onyomi: 'アン',
            kunyomi: 'やす.い, やす.まる, やす, やす.らか',
            jlptLevel: 'N5',
            components: '',
          ),
        );

    await _startSession(tester, content, app);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();

    expect(
      find.text('an / yasu.i, yasu.maru, yasu, yasu.raka'),
      findsOneWidget,
      reason: 'kanji reading list gets a romaji line too, punctuation intact',
    );

    final size = tester.getSize(find.text(longMeaning));
    expect(size.width, lessThanOrEqualTo(360 - 64), reason: 'must respect side padding');
    expect(size.height, greaterThan(30), reason: 'must wrap to 2+ lines, not clip to one');
  });

  testWidgets('new kanji-containing word starts on the learn walkthrough', (tester) async {
    final (content, app) = await _seededDatabases();
    await _startSession(tester, content, app);

    expect(find.text('New word'), findsOneWidget);
    expect(find.text('日'), findsWidgets);

    // Word step: reading (ひ) with its romaji underneath, same as the review card.
    expect(find.text('ひ'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);

    // Kanji step: the on/kun reading list gets a romaji line too.
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('ニチ / ひ'), findsOneWidget);
    expect(find.text('nichi / hi'), findsOneWidget);

    await _finishLearnFlow(tester);

    expect(find.text('Show answer'), findsOneWidget);
  });

  testWidgets('revealing a card shows rating buttons, rating advances the queue', (tester) async {
    final (content, app) = await _seededDatabases();
    await _startSession(tester, content, app);

    await _finishLearnFlow(tester);

    // The rating row's space is reserved before the reveal (so nothing
    // shifts), but it must not be visible or tappable until then.
    expect(find.text('Missed').hitTestable(), findsNothing);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();

    // Reading (ひ) is shown with its romaji underneath.
    expect(find.text('ひ'), findsOneWidget);
    expect(find.text('hi'), findsOneWidget);

    expect(find.text('How well did you remember?'), findsOneWidget);
    expect(find.text('Missed').hitTestable(), findsOneWidget);
    expect(find.text('Struggled').hitTestable(), findsOneWidget);
    expect(find.text('Got it').hitTestable(), findsOneWidget);
    expect(find.text('Easy').hitTestable(), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    // The seeded vocab word (日) and its standalone kanji card (日) are two
    // distinct deck items -- rating the first lands on the second.
    expect(find.text('Show answer'), findsOneWidget);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    expect(find.text('Session done'), findsOneWidget);

    // First-ever session today: the streak must already read 1 on this
    // screen (it used to stay at the launch-time 0 until the next launch).
    expect(find.text('Day streak'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(find.text('0'), findsOneWidget, reason: 'the Again count, not the streak');

    final cards = await app.select(app.reviewCards).get();
    expect(cards, hasLength(2));
    expect(cards.every((c) => c.reps == 1), isTrue);
  });
}
