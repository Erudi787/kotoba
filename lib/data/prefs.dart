import 'package:flutter/material.dart';

import 'app_database.dart';
import 'settings_store.dart';

/// Your preferences: session size and time limit, theme, romaji. Stored in
/// the app database's settings table (so a backup carries them) and shared
/// app-wide through [PrefsScope]. Changes apply immediately.
class Prefs extends ChangeNotifier {
  final SettingsStore? _store;

  Prefs(AppDatabase app) : _store = SettingsStore(app);

  /// Defaults only, never saved: for widgets shown outside the app (tests).
  Prefs.defaults() : _store = null;

  static const sessionSizes = [5, 10, 15, 20, 30];

  /// Minutes; 0 means no time limit.
  static const sessionMinuteOptions = [3, 5, 10, 15, 0];

  int _sessionSize = 15;
  int _sessionMinutes = 5;
  ThemeMode _theme = ThemeMode.system;
  bool _romaji = true;
  bool _reminderOn = false;
  int _reminderMinutes = 19 * 60;

  /// Cards per session (due first, then new).
  int get sessionSize => _sessionSize;

  /// The session time limit, or null for none.
  Duration? get sessionTimeCap => _sessionMinutes == 0 ? null : Duration(minutes: _sessionMinutes);
  int get sessionMinutes => _sessionMinutes;
  ThemeMode get theme => _theme;

  /// Whether romaji lines show under kana (handy at first, a crutch later).
  bool get romaji => _romaji;

  /// The daily reminder: off unless you turn it on.
  bool get reminderOn => _reminderOn;

  /// When it goes off, in minutes after midnight (default 7:00 PM).
  int get reminderMinutes => _reminderMinutes;

  static const _kSize = 'prefs.sessionSize';
  static const _kMinutes = 'prefs.sessionMinutes';
  static const _kTheme = 'prefs.theme';
  static const _kRomaji = 'prefs.romaji';
  static const _kReminderOn = 'prefs.reminderOn';
  static const _kReminderMinutes = 'prefs.reminderMinutes';

  /// Reads saved preferences; unreadable or missing ones keep their defaults.
  Future<void> load() async {
    final store = _store;
    if (store == null) return;
    try {
      final size = int.tryParse(await store.get(_kSize) ?? '');
      if (size != null && sessionSizes.contains(size)) _sessionSize = size;
      final minutes = int.tryParse(await store.get(_kMinutes) ?? '');
      if (minutes != null && sessionMinuteOptions.contains(minutes)) _sessionMinutes = minutes;
      final themeName = await store.get(_kTheme);
      final theme = ThemeMode.values.where((t) => t.name == themeName).firstOrNull;
      if (theme != null) _theme = theme;
      final romaji = await store.get(_kRomaji);
      if (romaji != null) _romaji = romaji == 'true';
      _reminderOn = await store.get(_kReminderOn) == 'true';
      final at = int.tryParse(await store.get(_kReminderMinutes) ?? '');
      if (at != null && at >= 0 && at < 24 * 60) _reminderMinutes = at;
    } catch (_) {}
    notifyListeners();
  }

  Future<void> setSessionSize(int v) => _set(() => _sessionSize = v, _kSize, '$v');
  Future<void> setSessionMinutes(int v) => _set(() => _sessionMinutes = v, _kMinutes, '$v');
  Future<void> setTheme(ThemeMode v) => _set(() => _theme = v, _kTheme, v.name);
  Future<void> setRomaji(bool v) => _set(() => _romaji = v, _kRomaji, '$v');
  Future<void> setReminderOn(bool v) => _set(() => _reminderOn = v, _kReminderOn, '$v');
  Future<void> setReminderMinutes(int v) => _set(() => _reminderMinutes = v, _kReminderMinutes, '$v');

  Future<void> _set(void Function() apply, String key, String value) async {
    apply();
    notifyListeners();
    try {
      await _store?.set(key, value);
    } catch (_) {
      // Applied for this run even if saving failed.
    }
  }
}

/// Makes [Prefs] available below it; rebuilds dependants when they change.
class PrefsScope extends InheritedNotifier<Prefs> {
  const PrefsScope({super.key, required Prefs prefs, required super.child}) : super(notifier: prefs);

  static final _defaults = Prefs.defaults();

  /// The app's preferences, or defaults when there's no scope (tests that
  /// pump a single screen).
  static Prefs of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PrefsScope>()?.notifier ?? _defaults;

  /// Like [of] without subscribing: for event handlers and async code.
  static Prefs read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PrefsScope>()?.notifier ?? _defaults;
}
