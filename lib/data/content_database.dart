import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

part 'content_database.g.dart';

/// Read-only dictionary content, built offline from JMdict + KANJIDIC2
/// by tool/seed_db and shipped as a bundled asset (assets/seed/content.sqlite).
/// Filtered to JLPT N5, N4 and N3 (see tool/seed_db/README.md for how the levels
/// are defined). Row ids are stable across rebuilds: review history points at them.
class Vocab extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get kanjiForm => text().nullable()(); // null if kana-only word
  TextColumn get reading => text()(); // kana reading
  TextColumn get meaning => text()(); // primary English gloss
  TextColumn get jlptLevel => text()(); // 'N5' | 'N4' | 'N3'

  /// JMdict's nfNN band (1 = the 500 most common words ... 48), or 49/50 for
  /// words that are tagged common but have no band. New words are introduced
  /// in ascending order of this; see tool/seed_db's frequency_rank().
  IntColumn get frequencyRank => integer().nullable()();
}

class Kanji extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get character => text()();
  TextColumn get meanings => text()(); // comma-separated English glosses
  TextColumn get onyomi => text()(); // comma-separated
  TextColumn get kunyomi => text()(); // comma-separated
  TextColumn get jlptLevel => text()();

  /// Component breakdown for the "learn" flow, e.g. "日:sun, 月:moon" for
  /// 明 — sourced from KRADFILE, not asserted etymology. See
  /// tool/seed_db/README.md for how this is built and why it's phrased as
  /// components, not a causal "why" story.
  TextColumn get components => text()();

  /// KANJIDIC2's newspaper-frequency rank, 1 = most common. New kanji are
  /// introduced N5, then N4, then N3, each by this.
  IntColumn get frequencyRank => integer().nullable()();
}

@DriftDatabase(tables: [Vocab, Kanji])
class ContentDatabase extends _$ContentDatabase {
  ContentDatabase() : super(_openConnection());

  /// For tests: pass e.g. `NativeDatabase.memory()` and drift creates the
  /// schema fresh, no asset/rootBundle loading involved.
  ContentDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => _expectedContentSchemaVersion;
}

/// Must equal CONTENT_SCHEMA_VERSION in tool/seed_db/build_content_db.py,
/// which stamps it into the asset as `PRAGMA user_version`. Two readers
/// depend on that one number: drift (it stores its schema version in
/// user_version, so schemaVersion above must match or it throws "bumped the
/// schema version without a migration strategy" on open) and
/// [_isCurrentVersion], which discards a stale on-device copy of the asset
/// before drift ever sees it. Bump both constants together; there is no
/// in-place migration, the content DB is replaced wholesale.
const _expectedContentSchemaVersion = 5;

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final dbFile = File(p.join(dir.path, 'kotoba_content.sqlite'));

    if (await dbFile.exists() && !await _isCurrentVersion(dbFile)) {
      await dbFile.delete();
    }

    if (!await dbFile.exists()) {
      final assetData = await rootBundle.load('assets/seed/content.sqlite');
      await dbFile.writeAsBytes(
        assetData.buffer.asUint8List(
          assetData.offsetInBytes,
          assetData.lengthInBytes,
        ),
      );
    }

    return NativeDatabase.createInBackground(dbFile);
  });
}

Future<bool> _isCurrentVersion(File dbFile) async {
  final db = sqlite3.open(dbFile.path);
  try {
    final result = db.select('PRAGMA user_version');
    final version = result.first['user_version'] as int;
    return version == _expectedContentSchemaVersion;
  } finally {
    db.dispose();
  }
}
