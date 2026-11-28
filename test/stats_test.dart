import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp, Scrollable, Semantics;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/fsrs.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/stats.dart';
import 'package:kotoba/features/stats/stats_screen.dart';
import 'package:kotoba/main.dart';

var _ids = 0;

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase app;
  final now = DateTime(2026, 11, 28, 20);

  setUp(() => app = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() => app.close());

  Future<int> card(String type, {double stability = 1, DateTime? due, DateTime? last}) =>
      app.into(app.reviewCards).insert(ReviewCardsCompanion.insert(
            contentType: type,
            contentId: ++_ids,
            stability: Value(stability),
            due: Value(due ?? now.add(const Duration(days: 30))),
            lastReviewedAt: Value(last),
          ));

  Future<void> log(int cardId, Rating rating, DateTime at) => app.into(app.reviewLogs).insert(
        ReviewLogsCompanion.insert(cardId: cardId, rating: rating.index + 1, elapsedDaysSincePrior: 0)
            .copyWith(reviewedAt: Value(at)),
      );

  group('Fsrs.retrievability', () {
    final fsrs = Fsrs();
    CardState state(double s, DateTime? last) =>
        CardState(stability: s, difficulty: 5, due: now, lastReviewedAt: last, reps: 1, lapses: 0);

    test('is 90% after exactly "stability" days (what stability means in FSRS)', () {
      final r = fsrs.retrievability(state(10, now.subtract(const Duration(days: 10))), now: now);
      expect(r, closeTo(0.9, 1e-9));
    });

    test('is 1 right after a review, falls with time, and is 0 for a never-reviewed card', () {
      expect(fsrs.retrievability(state(10, now), now: now), 1);
      final soon = fsrs.retrievability(state(10, now.subtract(const Duration(days: 2))), now: now);
      final later = fsrs.retrievability(state(10, now.subtract(const Duration(days: 40))), now: now);
      expect(soon, greaterThan(later));
      expect(fsrs.retrievability(state(10, null), now: now), 0);
    });
  });

  group('computeStats', () {
    test('nothing studied: empty', () async {
      final s = await computeStats(app, now: now);
      expect(s.empty, isTrue);
      expect(s.memoryNow, isNull);
      expect(s.retention30, isNull);
    });

    test('counts words (bundled and added) and kanji, and well-known cards', () async {
      await card('vocab', stability: 30);
      await card('user', stability: 2);
      await card('kanji', stability: 21);
      final s = await computeStats(app, now: now);
      expect(s.words, 2);
      expect(s.kanji, 1);
      expect(s.wellKnown, 2);
    });

    test('retention skips each card\'s first review and counts anything but Missed as remembered', () async {
      final a = await card('vocab');
      await log(a, Rating.again, now.subtract(const Duration(days: 5))); // first: learning, skipped
      await log(a, Rating.hard, now.subtract(const Duration(days: 4))); // remembered
      await log(a, Rating.again, now.subtract(const Duration(days: 3))); // missed
      await log(a, Rating.good, now.subtract(const Duration(days: 40))); // too old... but it's the earliest
      final s = await computeStats(app, now: now);
      // The 40-days-ago log is now the first (skipped and too old); the day-5
      // one counts: again, hard, again -> 1 of 3.
      expect(s.retention30, closeTo(1 / 3, 1e-9));
      expect(s.totalReviews, 4);
      expect(s.daysStudied, 4);
    });

    test('reviews per day: today last, 13 days ago first, older left out', () async {
      final c = await card('vocab');
      await log(c, Rating.good, now.subtract(const Duration(hours: 1)));
      await log(c, Rating.good, now.subtract(const Duration(hours: 2)));
      await log(c, Rating.good, now.subtract(const Duration(days: 1)));
      await log(c, Rating.good, now.subtract(const Duration(days: 13)));
      await log(c, Rating.good, now.subtract(const Duration(days: 14)));
      final s = await computeStats(app, now: now);
      expect(s.reviewsPerDay, hasLength(StudyStats.historyDays));
      expect(s.reviewsPerDay.last, 2);
      expect(s.reviewsPerDay[StudyStats.historyDays - 2], 1);
      expect(s.reviewsPerDay.first, 1);
      expect(s.reviewsPerDay.reduce((a, b) => a + b), 4);
    });

    test('forecast: overdue counts as today; beyond a week is left out', () async {
      await card('vocab', due: now.subtract(const Duration(days: 3))); // overdue
      await card('vocab', due: now.add(const Duration(hours: 2))); // later today
      await card('vocab', due: now.add(const Duration(days: 1)));
      await card('vocab', due: now.add(const Duration(days: 6)));
      await card('vocab', due: now.add(const Duration(days: 8)));
      final s = await computeStats(app, now: now);
      expect(s.forecast, [2, 1, 0, 0, 0, 0, 1], reason: '${s.forecast}');
    });

    test('memory now is the mean recall estimate over cards', () async {
      await card('vocab', stability: 10, last: now); // 1.0
      await card('vocab', stability: 10, last: now.subtract(const Duration(days: 10))); // 0.9
      final s = await computeStats(app, now: now);
      expect(s.memoryNow, closeTo(0.95, 1e-9));
    });
  });

  group('the screen', () {
    /// A bar whose screen-reader label is exactly [text].
    Finder barLabel(String text) =>
        find.byWidgetPredicate((w) => w is Semantics && w.properties.label == text);

    void phone(WidgetTester tester, {double textScale = 1.0}) {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });
    }

    Future<void> seedSome() async {
      final a = await card('vocab', stability: 25, last: now.subtract(const Duration(days: 2)));
      final b = await card('kanji', stability: 3, last: now.subtract(const Duration(days: 1)), due: now);
      await log(a, Rating.good, now.subtract(const Duration(days: 9)));
      await log(a, Rating.good, now.subtract(const Duration(days: 2)));
      await log(b, Rating.good, now.subtract(const Duration(days: 1)));
      await log(b, Rating.again, now.subtract(const Duration(hours: 1)));
    }

    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(home: StatsScreen(appDb: app, now: now)));
      await tester.pumpAndSettle();
    }

    testWidgets('Home has a Stats button', (tester) async {
      phone(tester);
      await tester.pumpWidget(KotobaApp(contentDb: ContentDatabase.forTesting(NativeDatabase.memory()), appDb: app));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Stats'));
      await tester.pumpAndSettle();
      expect(find.text('Stats start after your first session.'), findsOneWidget);
    });

    testWidgets('shows the counts, the recall figures and both charts', (tester) async {
      phone(tester);
      await seedSome();
      await show(tester);
      expect(find.text('Words'), findsOneWidget);
      expect(find.text('Kanji'), findsOneWidget);
      expect(find.text('Well known'), findsOneWidget);
      expect(find.textContaining("you'd likely remember right now"), findsOneWidget);
      expect(find.textContaining('of reviews remembered'), findsOneWidget);
      expect(find.text('Reviews, last 14 days'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Coming up'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Coming up'), findsOneWidget);
    });

    testWidgets('every bar has its exact number for screen readers and on tap', (tester) async {
      phone(tester);
      await seedSome();
      await show(tester);
      expect(barLabel('Today: 1 review'), findsOneWidget);
      expect(barLabel('Yesterday: 1 review'), findsOneWidget);
      expect(barLabel('9 days ago: 1 review'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Coming up'), 200, scrollable: find.byType(Scrollable).first);
      expect(barLabel('Today: 1 due'), findsOneWidget);
    });

    testWidgets('fits at 2x text on a small screen', (tester) async {
      phone(tester, textScale: 2.0);
      await seedSome();
      await show(tester);
      await tester.scrollUntilVisible(find.text('Coming up'), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  });
}
