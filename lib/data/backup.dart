import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';

import 'app_database.dart';

/// Backups of your progress: everything in the app database (review history,
/// study list, recent lookups, settings). The bundled content and the
/// dictionary aren't included; they come with the app.
///
/// A backup is a plain SQLite copy of the app database, taken with
/// `VACUUM INTO`, which gives a consistent snapshot even while the app is
/// using the database.
class BackupException implements Exception {
  final String message;
  const BackupException(this.message);
  @override
  String toString() => message;
}

/// What's in a backup (or in your current progress), for the confirmation.
class BackupInfo {
  final int schemaVersion;
  final int cards;
  final int reviews;
  final int addedWords;
  final DateTime? lastReview;

  const BackupInfo({
    required this.schemaVersion,
    required this.cards,
    required this.reviews,
    required this.addedWords,
    required this.lastReview,
  });
}

class Backups {
  final AppDatabase app;

  Backups(this.app);

  /// The tables a backup carries, children first (so clearing them in this
  /// order never leaves a review log pointing at a deleted card).
  static const _tables = ['review_logs', 'review_cards', 'user_words', 'recent_lookups', 'settings'];

  /// Name of the copy of your progress saved just before a restore.
  static const beforeRestoreName = 'kotoba-before-restore.sqlite';

  /// Writes a snapshot of your progress into [dir] and returns it, named for
  /// the day ("kotoba-backup-2026-11-28.sqlite").
  Future<File> export(Directory dir, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    final day = '${t.year}-${_two(t.month)}-${_two(t.day)}';
    return _snapshot(File(p.join(dir.path, 'kotoba-backup-$day.sqlite')));
  }

  Future<File> _snapshot(File dest) async {
    if (await dest.exists()) await dest.delete(); // VACUUM INTO won't overwrite
    await app.customStatement('VACUUM INTO ?', [dest.path]);
    return dest;
  }

  /// Your current progress, in the same terms as [inspect].
  Future<BackupInfo> current() async {
    Future<int> count(String table) async =>
        (await app.customSelect('SELECT count(*) AS n FROM $table').getSingle()).read<int>('n');
    final last = await app.customSelect('SELECT max(reviewed_at) AS t FROM review_logs').getSingle();
    final lastSeconds = last.read<int?>('t');
    return BackupInfo(
      schemaVersion: app.schemaVersion,
      cards: await count('review_cards'),
      reviews: await count('review_logs'),
      addedWords: await count('user_words'),
      lastReview: lastSeconds == null ? null : DateTime.fromMillisecondsSinceEpoch(lastSeconds * 1000),
    );
  }

  /// Checks [path] is a kotoba backup this version can read and says what's
  /// in it. Throws [BackupException] with a plain explanation if not.
  BackupInfo inspect(String path) {
    final Database db;
    try {
      db = sqlite3.open(path, mode: OpenMode.readOnly);
    } on SqliteException {
      throw const BackupException("That file couldn't be opened.");
    }
    try {
      final tables = _tableNames(db);
      if (!tables.contains('review_cards') || !tables.contains('review_logs')) {
        throw const BackupException("That isn't a kotoba backup.");
      }
      final version = db.select('PRAGMA user_version').first['user_version'] as int;
      if (version < 1) throw const BackupException("That isn't a kotoba backup.");
      if (version > app.schemaVersion) {
        throw const BackupException('That backup is from a newer version of kotoba. Update the app first.');
      }
      int count(String table) =>
          tables.contains(table) ? db.select('SELECT count(*) AS n FROM $table').first['n'] as int : 0;
      final last = db.select('SELECT max(reviewed_at) AS t FROM review_logs').first['t'] as int?;
      return BackupInfo(
        schemaVersion: version,
        cards: count('review_cards'),
        reviews: count('review_logs'),
        addedWords: count('user_words'),
        lastReview: last == null ? null : DateTime.fromMillisecondsSinceEpoch(last * 1000),
      );
    } on SqliteException {
      throw const BackupException("That file isn't a database kotoba can read.");
    } finally {
      db.dispose();
    }
  }

  /// Replaces your progress with the backup at [path]. First saves your
  /// current progress to [safetyDir]/[beforeRestoreName] (returned), so the
  /// restore can be undone by restoring that file. All-or-nothing: if any
  /// step fails, your progress is left exactly as it was.
  ///
  /// Older backups (fewer tables, fewer columns) restore fine: what they have
  /// is copied, the rest is left empty.
  Future<File> restore(String path, Directory safetyDir) async {
    inspect(path); // throws if it isn't something we can restore
    final safety = await _snapshot(File(p.join(safetyDir.path, beforeRestoreName)));

    await app.customStatement('ATTACH DATABASE ? AS bk', [path]);
    try {
      final backupTables = {
        for (final r in await app.customSelect("SELECT name FROM bk.sqlite_master WHERE type = 'table'").get())
          r.read<String>('name'),
      };
      await app.transaction(() async {
        for (final t in _tables) {
          await app.customStatement('DELETE FROM main.$t');
        }
        // Parents first when filling.
        for (final t in _tables.reversed) {
          if (!backupTables.contains(t)) continue;
          final mine = await _columns('main', t);
          final theirs = await _columns('bk', t);
          final shared = mine.where(theirs.contains).map((c) => '"$c"').join(', ');
          await app.customStatement('INSERT INTO main.$t ($shared) SELECT $shared FROM bk.$t');
        }
      });
    } finally {
      await app.customStatement('DETACH DATABASE bk');
    }
    return safety;
  }

  Future<List<String>> _columns(String schema, String table) async => [
        for (final r in await app.customSelect('PRAGMA $schema.table_info($table)').get()) r.read<String>('name'),
      ];

  static Set<String> _tableNames(Database db) => {
        for (final r in db.select("SELECT name FROM sqlite_master WHERE type = 'table'")) r['name'] as String,
      };

  static String _two(int n) => n.toString().padLeft(2, '0');
}
