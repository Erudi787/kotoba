import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show Scrollable;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/reminders.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/prefs.dart';
import 'package:kotoba/main.dart';

class FakeReminders implements Reminders {
  bool allow;
  final scheduled = <DateTime>[];
  final tests = <DateTime>[];
  int cancels = 0;
  int asks = 0;
  int settingsOpened = 0;
  FakeReminders({this.allow = true});

  @override
  Future<bool> requestPermission() async {
    asks++;
    return allow;
  }

  @override
  Future<void> scheduleDaily(DateTime first) async => scheduled.add(first);

  @override
  Future<void> scheduleTest(DateTime at) async => tests.add(at);

  @override
  Future<bool> openAppSettings() async {
    settingsOpened++;
    return true;
  }

  @override
  Future<void> cancel() async => cancels++;
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('nextReminder', () {
    final evening = 19 * 60;

    test('today, if the time is still ahead and you have not studied', () {
      expect(nextReminder(now: DateTime(2026, 11, 28, 9), minutesOfDay: evening, studiedToday: false),
          DateTime(2026, 11, 28, 19));
    });

    test('tomorrow, once the time has passed', () {
      expect(nextReminder(now: DateTime(2026, 11, 28, 20), minutesOfDay: evening, studiedToday: false),
          DateTime(2026, 11, 29, 19));
    });

    test('tomorrow, if you already studied today (no nagging)', () {
      expect(nextReminder(now: DateTime(2026, 11, 28, 9), minutesOfDay: evening, studiedToday: true),
          DateTime(2026, 11, 29, 19));
    });

    test('rolls over month and year ends', () {
      expect(nextReminder(now: DateTime(2026, 12, 31, 22), minutesOfDay: 7 * 60 + 30, studiedToday: false),
          DateTime(2027, 1, 1, 7, 30));
    });
  });

  group('syncReminder', () {
    late AppDatabase app;
    late FakeReminders fake;
    late Reminders real;
    final now = DateTime(2026, 11, 28, 9);

    setUp(() {
      app = AppDatabase.forTesting(NativeDatabase.memory());
      fake = FakeReminders();
      real = reminders;
      reminders = fake;
    });

    tearDown(() async {
      reminders = real;
      await app.close();
    });

    test('off: cancels, schedules nothing', () async {
      final prefs = Prefs(app);
      await syncReminder(app, prefs, now: now);
      expect(fake.cancels, 1);
      expect(fake.scheduled, isEmpty);
    });

    test('on: today at the chosen time; tomorrow once you have studied today', () async {
      final prefs = Prefs(app);
      await prefs.setReminderOn(true);
      await prefs.setReminderMinutes(20 * 60);
      await syncReminder(app, prefs, now: now);
      expect(fake.scheduled.last, DateTime(2026, 11, 28, 20));

      final card = await app.into(app.reviewCards).insert(ReviewCardsCompanion.insert(contentType: 'vocab', contentId: 1));
      await app.into(app.reviewLogs).insert(ReviewLogsCompanion.insert(cardId: card, rating: 3, elapsedDaysSincePrior: 0)
          .copyWith(reviewedAt: Value(now.subtract(const Duration(hours: 1)))));
      await syncReminder(app, prefs, now: now);
      expect(fake.scheduled.last, DateTime(2026, 11, 29, 20));
    });

    test('a failing notification service never throws', () async {
      reminders = _Broken();
      final prefs = Prefs(app);
      await prefs.setReminderOn(true);
      await expectLater(syncReminder(app, prefs, now: now), completes);
    });

    test('the setting is saved like the others', () async {
      final prefs = Prefs(app);
      await prefs.setReminderOn(true);
      await prefs.setReminderMinutes(7 * 60 + 15);
      final again = Prefs(app);
      await again.load();
      expect(again.reminderOn, isTrue);
      expect(again.reminderMinutes, 7 * 60 + 15);
    });
  });

  group('in the app', () {
    late AppDatabase app;
    late FakeReminders fake;
    late Reminders real;

    setUp(() {
      app = AppDatabase.forTesting(NativeDatabase.memory());
      fake = FakeReminders();
      real = reminders;
      reminders = fake;
    });

    tearDown(() => reminders = real);

    Future<void> openSettings(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(KotobaApp(contentDb: ContentDatabase.forTesting(NativeDatabase.memory()), appDb: app));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Daily reminder'), 100, scrollable: find.byType(Scrollable).first);
    }

    testWidgets('off by default; turning it on asks permission and schedules it', (tester) async {
      await openSettings(tester);
      expect(find.text('Time'), findsNothing);
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      expect(fake.asks, 1);
      expect(fake.scheduled, isNotEmpty);
      expect(find.text('Time'), findsOneWidget);
      expect(find.text('7:00 PM'), findsOneWidget);
    });

    testWidgets('if notifications are refused it stays off and says how to allow them', (tester) async {
      fake.allow = false;
      await openSettings(tester);
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      expect(fake.scheduled, isEmpty);
      expect(find.text('Time'), findsNothing);
      expect(find.textContaining('Notifications are off for kotoba'), findsOneWidget);
    });

    testWidgets('once on, explains phone restrictions and offers a test and app settings', (tester) async {
      await openSettings(tester);
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Send a test in 1 minute'), 100, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining('block reminders'), findsOneWidget);

      final before = DateTime.now();
      await tester.tap(find.text('Send a test in 1 minute'));
      await tester.pumpAndSettle();
      expect(fake.tests, hasLength(1));
      expect(fake.tests.single.difference(before).inSeconds, inInclusiveRange(55, 65));
      expect(fake.scheduled.last, isNot(fake.tests.single), reason: 'the daily one is untouched');
      expect(find.textContaining('Test reminder in about a minute'), findsOneWidget);

      await tester.tap(find.text('App settings'));
      await tester.pumpAndSettle();
      expect(fake.settingsOpened, 1);
    });

    testWidgets('turning it off cancels it', (tester) async {
      await openSettings(tester);
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      final before = fake.cancels;
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      expect(fake.cancels, greaterThan(before));
      expect(find.text('Time'), findsNothing);
    });
  });
}

class _Broken implements Reminders {
  @override
  Future<bool> requestPermission() async => throw Exception('no');
  @override
  Future<void> scheduleDaily(DateTime first) async => throw Exception('no');
  @override
  Future<void> scheduleTest(DateTime at) async => throw Exception('no');
  @override
  Future<bool> openAppSettings() async => throw Exception('no');
  @override
  Future<void> cancel() async => throw Exception('no');
}
