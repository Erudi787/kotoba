import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../data/app_database.dart';
import '../../data/backup.dart';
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

/// Settings. For now: your data (backup, restore, undo a restore) and
/// credits.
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
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: AbsorbPointer(
        absorbing: _busy,
        child: ListView(
          children: [
            if (_busy) const LinearProgressIndicator(),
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
