import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'dart:ui' show Size;

import 'package:flutter/material.dart' show ValueKey;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/features/home/home_screen.dart';
import 'package:kotoba/main.dart';

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late ContentDatabase content;
  late AppDatabase app;

  setUp(() {
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    app = AppDatabase.forTesting(NativeDatabase.memory());
  });

  Future<void> seedContent() async {
    await content.into(content.kanji).insert(
          KanjiCompanion.insert(
            character: '日',
            meanings: 'day, sun',
            onyomi: 'ニチ',
            kunyomi: 'ひ',
            jlptLevel: 'N5',
            components: '',
            frequencyRank: const Value(1),
          ),
        );
    await content.into(content.vocab).insert(
          VocabCompanion.insert(
            kanjiForm: const Value('日'),
            reading: 'ひ',
            meaning: 'day',
            jlptLevel: 'N5',
            frequencyRank: const Value(1),
          ),
        );
  }

  Future<void> openHome(WidgetTester tester) async {
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();
  }

  group('nextReviewLabel', () {
    final now = DateTime(2026, 6, 15, 23, 50);

    test('cards due right now beat everything', () {
      expect(nextReviewLabel(dueNow: 3, nextDue: DateTime(2026, 6, 20), now: now), 'now');
    });

    test('nothing scheduled is a dash', () {
      expect(nextReviewLabel(dueNow: 0, nextDue: null, now: now), '—');
    });

    test('later the same calendar day is "later today"', () {
      expect(
        nextReviewLabel(dueNow: 0, nextDue: DateTime(2026, 6, 15, 23, 55), now: now),
        'later today',
      );
    });

    test('compares calendar days, so 40 minutes past midnight is already "tomorrow"', () {
      expect(
        nextReviewLabel(dueNow: 0, nextDue: DateTime(2026, 6, 16, 0, 30), now: now),
        'tomorrow',
      );
    });

    test('further out reads as days / weeks', () {
      expect(nextReviewLabel(dueNow: 0, nextDue: DateTime(2026, 6, 18, 9), now: now), 'in 3 days');
      expect(nextReviewLabel(dueNow: 0, nextDue: DateTime(2026, 6, 29, 9), now: now), 'in 2 weeks');
    });
  });

  testWidgets('the Today strip is always on Home, reflecting the deck', (tester) async {
    await seedContent();
    // Noon, three calendar days out: "in 3 days" whatever time the test runs
    // (a plain now + 3 days can land on day 4 near midnight).
    final t = DateTime.now();
    final cardId = await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 1,
            due: Value(DateTime(t.year, t.month, t.day + 3, 12)),
          ),
        );
    await app.into(app.reviewLogs).insert(
          ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
        );
    await openHome(tester);

    expect(find.text('Reviewed today'), findsOneWidget);
    expect(find.text('In your deck'), findsOneWidget);
    expect(find.text('Next review'), findsOneWidget);
    expect(find.text('in 3 days'), findsOneWidget);
  });

  testWidgets('the week row marks studied days with a check and others as empty rings', (tester) async {
    await seedContent();
    final cardId = await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 1,
            due: Value(DateTime.now().add(const Duration(days: 5))),
          ),
        );
    // Studied today only.
    await app.into(app.reviewLogs).insert(
          ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
        );
    await openHome(tester);

    expect(find.byKey(const ValueKey('dot-studied')), findsOneWidget);
    expect(find.byKey(const ValueKey('dot-idle')), findsNWidgets(6));
  });

  testWidgets('a fresh app shows seven empty rings and no recap section', (tester) async {
    await seedContent();
    await openHome(tester);

    expect(find.byKey(const ValueKey('dot-studied')), findsNothing);
    expect(find.byKey(const ValueKey('dot-idle')), findsNWidgets(7));
    expect(find.text('MET TODAY'), findsNothing);
  });

  testWidgets('words met for the first time today are recapped on Home', (tester) async {
    await seedContent();
    final cardId = await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 1,
            due: Value(DateTime.now().add(const Duration(days: 3))),
          ),
        );
    await app.into(app.reviewLogs).insert(
          ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
        );
    await openHome(tester);

    expect(find.text('MET TODAY'), findsOneWidget);
    expect(find.text('日'), findsOneWidget);
    expect(find.text('day'), findsOneWidget);
  });

  testWidgets('a long list of new words is trimmed with a "+N more"', (tester) async {
    for (var i = 1; i <= 9; i++) {
      await content.into(content.vocab).insert(
            VocabCompanion.insert(
              kanjiForm: Value('語$i'),
              reading: 'ご$i',
              meaning: 'word $i',
              jlptLevel: 'N5',
            ),
          );
      final cardId = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(
              contentType: 'vocab',
              contentId: i,
              due: Value(DateTime.now().add(const Duration(days: 3))),
            ),
          );
      await app.into(app.reviewLogs).insert(
            ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
          );
    }
    await openHome(tester);

    expect(find.text('+3 more'), findsOneWidget);
  });

  testWidgets('a crowded Home at phone size and 2x text scale scrolls instead of overflowing', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });

    for (var i = 1; i <= 9; i++) {
      await content.into(content.vocab).insert(
            VocabCompanion.insert(
              kanjiForm: Value('語$i'),
              reading: 'ご$i',
              meaning: 'a rather long English meaning number $i',
              jlptLevel: 'N5',
            ),
          );
      final cardId = await app.into(app.reviewCards).insert(
            ReviewCardsCompanion.insert(
              contentType: 'vocab',
              contentId: i,
              due: Value(DateTime.now().add(const Duration(days: 3))),
            ),
          );
      await app.into(app.reviewLogs).insert(
            ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
          );
    }
    await openHome(tester);

    expect(tester.takeException(), isNull, reason: 'no RenderFlex overflow');
    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('Next review'), findsOneWidget, reason: 'strip is still in the tree, reachable by scrolling');
  });

  testWidgets('an empty app still shows the strip with calm placeholders', (tester) async {
    await openHome(tester);

    expect(find.text('Reviewed today'), findsOneWidget);
    expect(find.text('In your deck'), findsOneWidget);
    expect(find.text('Next review'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
  });

  testWidgets('opens on Home with what is new today and one Start button', (tester) async {
    await seedContent();
    await openHome(tester);

    expect(find.text('kotoba'), findsOneWidget);
    expect(find.text('Ready when you are'), findsOneWidget);
    expect(find.text('2 new'), findsOneWidget);
    expect(find.text("Start today's session"), findsOneWidget);
    expect(find.text('Study a bit more'), findsNothing);
    // Home is not the session: no card on screen yet.
    expect(find.text('Show answer'), findsNothing);
  });

  testWidgets('shows due cards ahead of new ones', (tester) async {
    await seedContent();
    await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 1,
            due: Value(DateTime.now().subtract(const Duration(days: 2))),
          ),
        );
    await openHome(tester);

    expect(find.text('1 to review · 1 new'), findsOneWidget);
  });

  testWidgets('with nothing to study it says so and offers no button', (tester) async {
    await openHome(tester);

    expect(find.text('All caught up'), findsOneWidget);
    expect(find.text("Start today's session"), findsNothing);
    expect(find.text('Study a bit more'), findsNothing);
  });

  testWidgets('the Start button opens the session', (tester) async {
    await seedContent();
    await openHome(tester);

    await tester.tap(find.text("Start today's session"));
    await tester.pumpAndSettle();

    expect(find.text('New word'), findsOneWidget, reason: 'day (kanji word) starts on the walkthrough');
  });

  testWidgets('the close button leaves a session mid-way, back to Home, losing nothing', (tester) async {
    await seedContent();
    await openHome(tester);
    await tester.tap(find.text("Start today's session"));
    await tester.pumpAndSettle();
    expect(find.text('New word'), findsOneWidget);

    // On the walkthrough, before anything has been rated.
    await tester.tap(find.byTooltip('Back to Home'));
    await tester.pumpAndSettle();

    expect(find.text('Ready when you are'), findsOneWidget);
    expect(find.text("Start today's session"), findsOneWidget);
    expect(await app.select(app.reviewCards).get(), isEmpty, reason: 'nothing was rated');

    // And the same from a card, after rating one: that rating is kept.
    await tester.tap(find.text("Start today's session"));
    await tester.pumpAndSettle();
    while (find.text('Start reviewing').evaluate().isEmpty) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Start reviewing'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Back to Home'));
    await tester.pumpAndSettle();

    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('1 card reviewed.'), findsOneWidget);
    expect(await app.select(app.reviewCards).get(), hasLength(1));
  });

  testWidgets('finishing a session and tapping Done returns to a quiet "done" Home', (tester) async {
    await seedContent();
    await openHome(tester);
    await tester.tap(find.text("Start today's session"));
    await tester.pumpAndSettle();

    // Walkthrough -> start reviewing -> rate both cards (the word and its kanji).
    while (find.text('Start reviewing').evaluate().isEmpty) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Start reviewing'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Show answer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
    }
    expect(find.text('Session done'), findsOneWidget);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('2 cards reviewed.'), findsOneWidget);
    expect(find.text("Start today's session"), findsNothing);
    // This tiny deck is now exhausted, so there's nothing to keep going with.
    expect(find.text('Study a bit more'), findsNothing);
  });

  testWidgets('studied today with cards left: Start steps back to a quiet "keep going"', (tester) async {
    await seedContent();
    // One card already reviewed today; the other item is still new.
    final cardId = await app.into(app.reviewCards).insert(
          ReviewCardsCompanion.insert(
            contentType: 'vocab',
            contentId: 1,
            due: Value(DateTime.now().add(const Duration(days: 3))),
          ),
        );
    await app.into(app.reviewLogs).insert(
          ReviewLogsCompanion.insert(cardId: cardId, rating: 3, elapsedDaysSincePrior: 0),
        );
    await openHome(tester);

    expect(find.text('Done for today'), findsOneWidget);
    expect(find.text('1 card reviewed.'), findsOneWidget);
    // The primary Start button steps back so it doesn't invite "one more".
    expect(find.text("Start today's session"), findsNothing);
    expect(find.text('Study a bit more'), findsOneWidget);
  });
}
