import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/reminders.dart';
import '../../data/app_database.dart';
import '../../data/backup.dart';
import '../../data/prefs.dart';
import '../dictionary/credits_screen.dart';

/// Hands a file to the system share sheet (Drive, email, Files...).
typedef ShareFile = Future<void> Function(File file);

/// Asks for a file; null if cancelled.
typedef PickFile = Future<String?> Function();

Future<void> _shareWithSystem(File file) async {
  await SharePlus.instance.share(ShareParams(
    files: [XFile(file.path)],
    subject: 'kotoba backup',
    text: 'My kotoba progress (restore it from Settings > Restore from backup).',
  ));
}

Future<String?> _pickWithSystem() async {
  final result = await FilePicker.pickFiles(dialogTitle: 'Choose a kotoba backup');
  return result?.files.single.path;
}

/// Settings: study (session size, time limit), appearance (theme, romaji),
/// your data (backup, restore, undo a restore) and credits.
class SettingsScreen extends StatefulWidget {
  final AppDatabase appDb;

  // Injectable for tests (the real ones need the platform).
  final ShareFile share;
  final PickFile pick;
  final Future<Directory> Function() exportDir;
  final Future<Directory> Function() safetyDir;

  const SettingsScreen({
    super.key,
    required this.appDb,
    this.share = _shareWithSystem,
    this.pick = _pickWithSystem,
    this.exportDir = getTemporaryDirectory,
    this.safetyDir = getApplicationDocumentsDirectory,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final Backups _backups = Backups(widget.appDb);
  bool _busy = false;
  File? _undoFile;

  @override
  void initState() {
    super.initState();
    _findUndo();
  }

  Future<void> _findUndo() async {
    try {
      final f = File(p.join((await widget.safetyDir()).path, Backups.beforeRestoreName));
      final exists = await f.exists();
      if (mounted) setState(() => _undoFile = exists ? f : null);
    } catch (_) {}
  }

  void _say(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _export() async {
    setState(() => _busy = true);
    try {
      final file = await _backups.export(await widget.exportDir());
      await widget.share(file);
    } catch (e) {
      if (mounted) _say("Couldn't make the backup: $e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restoreFrom(String path, {required bool undo}) async {
    final BackupInfo incoming;
    try {
      incoming = _backups.inspect(path);
    } on BackupException catch (e) {
      if (mounted) _say(e.message);
      return;
    }
    final now = await _backups.current();
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(undo ? 'Undo the last restore?' : 'Replace your progress?'),
        content: Text(
          'On this phone now: ${_describe(now)}\n\n'
          '${undo ? 'Before the restore' : 'In the backup'}: ${_describe(incoming)}\n\n'
          'Your current progress is saved first, so you can undo this.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(undo ? 'Undo' : 'Replace')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busy = true);
    try {
      // Restoring the undo file must not overwrite it before reading it: copy
      // it aside first.
      var source = path;
      if (undo) {
        final copy = await File(path).copy('${(await widget.exportDir()).path}/kotoba-undo-source.sqlite');
        source = copy.path;
      }
      await _backups.restore(source, await widget.safetyDir());
      if (mounted) _say(undo ? 'Back to how it was.' : 'Restored: ${incoming.cards} cards.');
    } catch (e) {
      if (mounted) _say("Couldn't restore. Nothing was changed. ($e)");
    } finally {
      if (mounted) setState(() => _busy = false);
      await _findUndo();
    }
  }

  Future<void> _restore() async {
    final path = await widget.pick();
    if (path == null) return;
    await _restoreFrom(path, undo: false);
  }

  Future<void> _setReminder(Prefs prefs, bool on) async {
    if (on && !await reminders.requestPermission().catchError((_) => false)) {
      if (mounted) _say('Notifications are off for kotoba. Turn them on in Android Settings > Apps > kotoba.');
      return;
    }
    await prefs.setReminderOn(on);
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

  Future<void> _openAppSettings() async {
    final opened = await reminders.openAppSettings().catchError((_) => false);
    if (!opened && mounted) _say('Open Android Settings > Apps > kotoba.');
  }

  Future<void> _pickReminderTime(Prefs prefs) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: prefs.reminderMinutes ~/ 60, minute: prefs.reminderMinutes % 60),
    );
    if (picked == null) return;
    await prefs.setReminderMinutes(picked.hour * 60 + picked.minute);
    await syncReminder(widget.appDb, prefs);
  }

  static String _describe(BackupInfo i) {
    final last = i.lastReview;
    final when = last == null ? 'no reviews yet' : 'last review ${last.year}-${_two(last.month)}-${_two(last.day)}';
    final added = i.addedWords == 0 ? '' : ', ${i.addedWords} added words';
    return '${i.cards} cards, ${i.reviews} reviews$added ($when).';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final prefs = PrefsScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          children: [
            if (_busy) const LinearProgressIndicator(),
            _Heading('STUDY', color: muted),
            _Choices<int>(
              title: 'Cards per session',
              detail: 'Due reviews first, then new words to fill it up.',
              options: {for (final n in Prefs.sessionSizes) n: '$n'},
              value: prefs.sessionSize,
              onChanged: prefs.setSessionSize,
            ),
            _Choices<int>(
              title: 'Session time limit',
              detail: 'A session ends early when time is up, wherever you are.',
              options: {for (final m in Prefs.sessionMinuteOptions) m: m == 0 ? 'No limit' : '$m min'},
              value: prefs.sessionMinutes,
              onChanged: prefs.setSessionMinutes,
            ),
            const Divider(),
            _Heading('REMINDER', color: muted),
            SwitchListTile(
              title: const Text('Daily reminder'),
              subtitle: const Text("One gentle nudge a day. Skipped once you've studied that day."),
              value: prefs.reminderOn,
              onChanged: (on) => _setReminder(prefs, on),
            ),
            if (prefs.reminderOn)
              ListTile(
                leading: const Icon(Icons.schedule),
                title: const Text('Time'),
                trailing: Text(
                  TimeOfDay(hour: prefs.reminderMinutes ~/ 60, minute: prefs.reminderMinutes % 60).format(context),
                  style: theme.textTheme.titleMedium,
                ),
                onTap: () => _pickReminderTime(prefs),
              ),
            if (prefs.reminderOn)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Some phones (itel, Tecno, Infinix and others) block reminders from apps '
                      "that aren't open. If yours doesn't arrive, allow kotoba to auto-start "
                      '(in Phone Master or the app\'s settings) and set its battery use to '
                      'no restrictions.',
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton(onPressed: _sendTest, child: const Text('Send a test in 1 minute')),
                        TextButton(onPressed: _openAppSettings, child: const Text('App settings')),
                      ],
                    ),
                  ],
                ),
              ),
            const Divider(),
            _Heading('APPEARANCE', color: muted),
            _Choices<ThemeMode>(
              title: 'Theme',
              options: const {ThemeMode.system: 'Like the phone', ThemeMode.light: 'Light', ThemeMode.dark: 'Dark'},
              value: prefs.theme,
              onChanged: prefs.setTheme,
            ),
            SwitchListTile(
              title: const Text('Show romaji'),
              subtitle: const Text('Under kana readings. Turn off once kana feels easy.'),
              value: prefs.romaji,
              onChanged: prefs.setRomaji,
            ),
            const Divider(),
            _Heading('YOUR DATA', color: muted),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Your progress lives only on this phone. Now and then, save a backup somewhere '
                'safe, like Google Drive or an email to yourself.',
                style: theme.textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: const Text('Export backup'),
              subtitle: const Text('Your reviews, study list and settings, as one file'),
              onTap: _export,
            ),
            ListTile(
              leading: const Icon(Icons.settings_backup_restore),
              title: const Text('Restore from backup'),
              subtitle: const Text("Replace this phone's progress with a backup"),
              onTap: _restore,
            ),
            if (_undoFile != null)
              ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Undo last restore'),
                subtitle: const Text('Go back to your progress from just before it'),
                onTap: () => _restoreFrom(_undoFile!.path, undo: true),
              ),
            const Divider(),
            _Heading('ABOUT', color: muted),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Credits & licences'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CreditsScreen())),
            ),
          ],
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  final Color color;

  const _Heading(this.text, {required this.color});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
        child: Text(text, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color)),
      );
}

/// A titled row of choice chips (wraps rather than overflowing at large text).
class _Choices<T> extends StatelessWidget {
  final String title;
  final String? detail;
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  const _Choices({required this.title, this.detail, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          if (detail != null)
            Text(detail!, style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final e in options.entries)
                ChoiceChip(
                  label: Text(e.value),
                  selected: e.key == value,
                  onSelected: (_) => onChanged(e.key),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
