import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show FilledButton, MaterialPageRoute, Navigator, Scaffold, Scrollable, SizedBox;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/reminders.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/prefs.dart';
import 'package:kotoba/features/setup/reminder_setup_screen.dart';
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

  bool notifications = true;
  bool background = false;
  bool hasAutoStart = true;
  int backgroundAsks = 0;
  int autoStartOpened = 0;

  @override
  Future<bool> notificationsAllowed() async => notifications;

  @override
  Future<bool> backgroundAllowed() async => background;

  @override
  Future<bool> requestBackground() async {
    backgroundAsks++;
    background = true; // as if the user tapped Allow in Android's dialog
    return true;
  }

  @override
  Future<bool> openAutoStart() async {
    if (!hasAutoStart) return false;
    autoStartOpened++;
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

    testWidgets('Settings has a row that opens the reminder setup', (tester) async {
      await openSettings(tester);
      await tester.scrollUntilVisible(find.text('Make sure reminders arrive'), 100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.text('Make sure reminders arrive'));
      await tester.pumpAndSettle();
      expect(find.text('A gentle daily reminder'), findsOneWidget);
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

  group('reminder setup', () {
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

    void phone(WidgetTester tester, {double textScale = 1.0}) {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });
    }

    Future<void> showSetup(WidgetTester tester, {double textScale = 1.0}) async {
      phone(tester, textScale: textScale);
      await tester.pumpWidget(KotobaApp(contentDb: ContentDatabase.forTesting(NativeDatabase.memory()), appDb: app));
      await tester.pumpAndSettle();
      final ctx = tester.element(find.byType(Scaffold).first);
      Navigator.of(ctx).push(MaterialPageRoute<void>(builder: (_) => ReminderSetupScreen(appDb: app)));
      await tester.pumpAndSettle();
    }

    Future<void> tapText(WidgetTester tester, Finder f) async {
      await tester.scrollUntilVisible(f, 100, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    testWidgets('shows what is already allowed and asks for what is not', (tester) async {
      fake.notifications = true;
      fake.background = false;
      await showSetup(tester);
      expect(find.text('Allowed'), findsOneWidget, reason: 'notifications');
      expect(find.widgetWithText(FilledButton, 'Allow'), findsOneWidget, reason: 'background still to do');

      await tapText(tester, find.widgetWithText(FilledButton, 'Allow'));
      expect(fake.backgroundAsks, 1, reason: "Android's own dialog was asked for");
      expect(find.text('Allowed'), findsNWidgets(2), reason: 're-checked after the dialog');
    });

    testWidgets('Auto-start opens the phone maker page, or app settings with a hint', (tester) async {
      await showSetup(tester);
      await tapText(tester, find.widgetWithText(FilledButton, 'Open'));
      expect(fake.autoStartOpened, 1);

      fake.hasAutoStart = false;
      await tapText(tester, find.widgetWithText(FilledButton, 'Open'));
      expect(fake.settingsOpened, 1);
      expect(find.textContaining("Couldn't open the auto-start page"), findsOneWidget);
    });

    testWidgets('turning the reminder on here schedules it; the test button sends a one-off', (tester) async {
      await showSetup(tester);
      await tester.tap(find.text('Daily reminder'));
      await tester.pumpAndSettle();
      expect(fake.scheduled, isNotEmpty);
      expect(find.text('Time'), findsOneWidget);

      await tapText(tester, find.text('Send a test in 1 minute'));
      expect(fake.tests, hasLength(1));
      expect(find.textContaining('Test reminder in about a minute'), findsOneWidget);
    });

    testWidgets('fits at 2x text on a small screen', (tester) async {
      await showSetup(tester, textScale: 2.0);
      await tester.scrollUntilVisible(find.text('Done'), 200, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
    });

    testWidgets('first launch shows it once, with Skip; later launches do not', (tester) async {
      phone(tester);
      final content = ContentDatabase.forTesting(NativeDatabase.memory());
      await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app, firstLaunchSetup: true));
      await tester.pumpAndSettle();
      expect(find.text('A gentle daily reminder'), findsOneWidget);
      await tester.tap(find.text('Skip for now'));
      await tester.pumpAndSettle();
      expect(find.text('A gentle daily reminder'), findsNothing);
      expect(find.text('kotoba'), findsOneWidget, reason: 'back on Home');

      // "Restart" the app on the same data: no setup this time.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app, firstLaunchSetup: true));
      await tester.pumpAndSettle();
      expect(find.text('A gentle daily reminder'), findsNothing);
    });

    testWidgets('without firstLaunchSetup (tests, desktop) it never appears on its own', (tester) async {
      phone(tester);
      await tester.pumpWidget(KotobaApp(contentDb: ContentDatabase.forTesting(NativeDatabase.memory()), appDb: app));
      await tester.pumpAndSettle();
      expect(find.text('A gentle daily reminder'), findsNothing);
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
  Future<bool> notificationsAllowed() async => throw Exception('no');
  @override
  Future<bool> backgroundAllowed() async => throw Exception('no');
  @override
  Future<bool> requestBackground() async => throw Exception('no');
  @override
  Future<bool> openAutoStart() async => throw Exception('no');
  @override
  Future<void> cancel() async => throw Exception('no');
}
