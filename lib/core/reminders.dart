import 'dart:io' show Platform;

import 'package:drift/drift.dart' show ComparableExpr;
import 'package:flutter/services.dart' show MethodChannel, MissingPluginException, PlatformException;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/app_database.dart';
import '../data/prefs.dart';

/// When the daily reminder should next go off: today at [minutesOfDay] if
/// that's still ahead and you haven't studied yet today, otherwise tomorrow.
/// (So once you've studied, today's reminder is skipped.)
DateTime nextReminder({required DateTime now, required int minutesOfDay, required bool studiedToday}) {
  final h = minutesOfDay ~/ 60, m = minutesOfDay % 60;
  final todayAt = DateTime(now.year, now.month, now.day, h, m);
  if (!studiedToday && todayAt.isAfter(now)) return todayAt;
  return DateTime(now.year, now.month, now.day + 1, h, m);
}

/// The phone's notifications, behind an interface so tests can use a fake.
abstract class Reminders {
  /// Asks to show notifications (a system prompt on Android 13+; already
  /// allowed on older versions). True if allowed.
  Future<bool> requestPermission();

  /// Schedules the reminder at [first], then daily at the same time.
  Future<void> scheduleDaily(DateTime first);

  /// A one-off test reminder at [at], separate from the daily one, so you
  /// can close the app and check reminders actually arrive on this phone.
  Future<void> scheduleTest(DateTime at);

  /// Opens kotoba's page in the phone's settings (notifications, battery,
  /// and on some phones auto-start). False if it couldn't.
  Future<bool> openAppSettings();

  /// Whether kotoba's notifications are switched on for this phone.
  Future<bool> notificationsAllowed();

  /// Whether Android lets kotoba run in the background unrestricted (exempt
  /// from battery optimisation).
  Future<bool> backgroundAllowed();

  /// Shows Android's own "let kotoba run in the background?" dialog. False if
  /// it couldn't be shown.
  Future<bool> requestBackground();

  /// Opens the phone maker's auto-start page (Phone Master on itel, Tecno and
  /// Infinix). False on phones without one we know.
  Future<bool> openAutoStart();

  Future<void> cancel();
}

/// Android notifications via flutter_local_notifications. A no-op on other
/// platforms (including test runs on a desktop).
class SystemReminders implements Reminders {
  static const _id = 1;
  static const _testId = 2;
  static const _system = MethodChannel('kotoba/system');

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'daily_reminder',
      'Daily reminder',
      channelDescription: 'One gentle reminder a day to study',
      importance: Importance.defaultImportance,
      priority: Priority.defaultPriority,
    ),
  );
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;

  bool get _supported => Platform.isAndroid;

  Future<void> _setUp() async {
    if (_ready) return;
    tzdata.initializeTimeZones();
    try {
      final zone = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(zone.identifier));
    } catch (_) {
      // Unknown zone name: fall back to UTC offsets via the device clock below.
    }
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    if (!_supported) return false;
    await _setUp();
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    return await android?.requestNotificationsPermission() ?? true;
  }

  @override
  Future<void> scheduleDaily(DateTime first) async {
    if (!_supported) return;
    await _setUp();
    await _plugin.zonedSchedule(
      id: _id,
      title: 'kotoba',
      body: 'A few words are waiting. A couple of minutes is plenty.',
      scheduledDate: tz.TZDateTime.from(first, tz.local),
      notificationDetails: _details,
      // Inexact: no special "alarms" permission, and a few minutes late is fine.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time,
    );
  }

  @override
  Future<void> scheduleTest(DateTime at) async {
    if (!_supported) return;
    await _setUp();
    await _plugin.zonedSchedule(
      id: _testId,
      title: 'kotoba',
      body: 'Test reminder: if you can see this, reminders work on this phone.',
      scheduledDate: tz.TZDateTime.from(at, tz.local),
      notificationDetails: _details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }

  @override
  Future<bool> openAppSettings() => _call('openAppSettings');

  @override
  Future<bool> notificationsAllowed() => _call('notificationsEnabled');

  @override
  Future<bool> backgroundAllowed() => _call('backgroundAllowed');

  @override
  Future<bool> requestBackground() => _call('requestBackground');

  @override
  Future<bool> openAutoStart() => _call('openAutoStart');

  /// A yes/no from the app's own Android code (MainActivity.kt); false when
  /// it isn't there (not Android) or fails.
  Future<bool> _call(String method) async {
    if (!_supported) return false;
    try {
      return await _system.invokeMethod<bool>(method) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> cancel() async {
    if (!_supported) return;
    await _setUp();
    await _plugin.cancel(id: _id);
  }
}

/// The app's reminders. Tests replace it with a fake.
Reminders reminders = SystemReminders();

/// Brings the scheduled reminder in line with [prefs] and today's studying:
/// off -> cancelled; on -> next at the chosen time, skipping today once
/// you've studied. Called when Home refreshes and when the setting changes.
/// Never throws: a reminder problem mustn't break the app.
Future<void> syncReminder(AppDatabase app, Prefs prefs, {DateTime? now}) async {
  try {
    if (!prefs.reminderOn) {
      await reminders.cancel();
      return;
    }
    final t = now ?? DateTime.now();
    final midnight = DateTime(t.year, t.month, t.day);
    final studiedToday = await (app.select(app.reviewLogs)
              ..where((l) => l.reviewedAt.isBiggerOrEqualValue(midnight))
              ..limit(1))
            .getSingleOrNull() !=
        null;
    await reminders.scheduleDaily(
      nextReminder(now: t, minutesOfDay: prefs.reminderMinutes, studiedToday: studiedToday),
    );
  } catch (_) {}
}
