import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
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

    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();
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
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();

    expect(find.text('New word'), findsOneWidget);
    expect(find.text('日'), findsWidgets);

    await _finishLearnFlow(tester);

    expect(find.text('Show answer'), findsOneWidget);
  });

  testWidgets('revealing a card shows rating buttons, rating advances the queue', (tester) async {
    final (content, app) = await _seededDatabases();
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();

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

    final cards = await app.select(app.reviewCards).get();
    expect(cards, hasLength(2));
    expect(cards.every((c) => c.reps == 1), isTrue);
  });
}
