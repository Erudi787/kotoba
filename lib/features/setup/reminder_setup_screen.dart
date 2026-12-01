import 'package:flutter/material.dart';

import '../../core/reminders.dart';
import '../../data/app_database.dart';
import '../../data/prefs.dart';

/// "Get a gentle daily reminder": shown once on first launch (and from
/// Settings). Turns the reminder on, and walks through what the phone has to
/// allow for it to arrive. Each step makes the real request (Android's own
/// dialogs) and shows whether it's done; statuses refresh when you come back
/// from a settings page. Nothing here is required: the app works without it.
class ReminderSetupScreen extends StatefulWidget {
  final AppDatabase appDb;

  /// First launch: "Skip for now" instead of a back arrow.
  final bool firstLaunch;

  const ReminderSetupScreen({super.key, required this.appDb, this.firstLaunch = false});

  @override
  State<ReminderSetupScreen> createState() => _ReminderSetupScreenState();
}

class _ReminderSetupScreenState extends State<ReminderSetupScreen> with WidgetsBindingObserver {
  bool? _notifications;
  bool? _background;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back from a system dialog or settings page: re-check.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final n = await reminders.notificationsAllowed().catchError((_) => false);
    final b = await reminders.backgroundAllowed().catchError((_) => false);
    if (mounted) {
      setState(() {
        _notifications = n;
        _background = b;
      });
    }
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _allowNotifications() async {
    final ok = await reminders.requestPermission().catchError((_) => false);
    if (!ok) await reminders.openAppSettings().catchError((_) => false);
    await _refresh();
  }

  Future<void> _allowBackground() async {
    final shown = await reminders.requestBackground().catchError((_) => false);
    if (!shown) {
      final opened = await reminders.openAppSettings().catchError((_) => false);
      if (!opened && mounted) _say('Open Android Settings > Apps > kotoba > Battery.');
    }
    await _refresh();
  }

  Future<void> _openAutoStart() async {
    final opened = await reminders.openAutoStart().catchError((_) => false);
    if (opened) return;
    await reminders.openAppSettings().catchError((_) => false);
    if (mounted) _say("Couldn't open the auto-start page directly. Look for Auto-start in this app's settings.");
  }

  Future<void> _setReminder(Prefs prefs, bool on) async {
    if (on && !await reminders.requestPermission().catchError((_) => false)) {
      if (mounted) _say('Notifications are off for kotoba. Allow them below first.');
      await _refresh();
      return;
    }
    await prefs.setReminderOn(on);
    await syncReminder(widget.appDb, prefs);
    await _refresh();
  }

  Future<void> _pickTime(Prefs prefs) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: prefs.reminderMinutes ~/ 60, minute: prefs.reminderMinutes % 60),
    );
    if (picked == null) return;
    await prefs.setReminderMinutes(picked.hour * 60 + picked.minute);
    await syncReminder(widget.appDb, prefs);
  }

  Future<void> _sendTest() async {
    try {
      await reminders.scheduleTest(DateTime.now().add(const Duration(minutes: 1)));
      if (mounted) _say('Test reminder in about a minute. Close kotoba and wait for it.');
    } catch (_) {
      if (mounted) _say("Couldn't schedule a test reminder.");
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final prefs = PrefsScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        automaticallyImplyLeading: !widget.firstLaunch,
        actions: [
          if (widget.firstLaunch)
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Skip for now')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
        children: [
          Text('A gentle daily reminder', style: theme.textTheme.headlineSmall),
          const SizedBox(height: 6),
          Text(
            "Once a day, at a time you pick, kotoba can remind you to study. It's skipped on days "
            "you've already studied. For it to reach you, your phone has to allow a few things. "
            'All optional: the app works fine without them.',
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Daily reminder'),
            value: prefs.reminderOn,
            onChanged: (on) => _setReminder(prefs, on),
          ),
          if (prefs.reminderOn)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: const Text('Time'),
              trailing: Text(
                TimeOfDay(hour: prefs.reminderMinutes ~/ 60, minute: prefs.reminderMinutes % 60).format(context),
                style: theme.textTheme.titleMedium,
              ),
              onTap: () => _pickTime(prefs),
            ),
          const SizedBox(height: 16),
          Text('WHAT YOUR PHONE NEEDS TO ALLOW', style: theme.textTheme.labelSmall?.copyWith(color: muted)),
          _Step(
            icon: Icons.notifications_outlined,
            title: 'Notifications',
            detail: 'So the reminder can appear at all.',
            done: _notifications,
            action: 'Allow',
            onAction: _allowNotifications,
          ),
          _Step(
            icon: Icons.battery_charging_full_outlined,
            title: 'Run in the background',
            detail: "So Android doesn't hold the reminder back to save battery.",
            done: _background,
            action: 'Allow',
            onAction: _allowBackground,
          ),
          _Step(
            icon: Icons.restart_alt,
            title: 'Auto-start',
            detail: 'On itel, Tecno, Infinix, Xiaomi and some others the phone drops reminders from apps '
                "that aren't open. Find kotoba in the list and switch it on. (The phone doesn't tell "
                "apps whether this is on, so it can't be ticked here.)",
            done: null,
            action: 'Open',
            onAction: _openAutoStart,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _sendTest,
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Send a test in 1 minute'),
          ),
          const SizedBox(height: 8),
          Text(
            'Then close kotoba. If the test arrives, reminders work on this phone.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          const SizedBox(height: 16),
          FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
        ],
      ),
    );
  }
}

/// One thing the phone has to allow: what and why, whether it's done (null =
/// can't tell), and a button that asks for it.
class _Step extends StatelessWidget {
  final IconData icon;
  final String title;
  final String detail;
  final bool? done;
  final String action;
  final VoidCallback onAction;

  const _Step({
    required this.icon,
    required this.title,
    required this.detail,
    required this.done,
    required this.action,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: muted),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                Text(detail, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
                const SizedBox(height: 6),
                if (done == true)
                  Row(
                    children: [
                      Icon(Icons.check_circle, size: 18, color: scheme.primary),
                      const SizedBox(width: 6),
                      Text('Allowed', style: theme.textTheme.labelLarge?.copyWith(color: scheme.primary)),
                    ],
                  )
                else
                  FilledButton.tonal(onPressed: onAction, child: Text(action)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
