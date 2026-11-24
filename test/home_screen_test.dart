import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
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
