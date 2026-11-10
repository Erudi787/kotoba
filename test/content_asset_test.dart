import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/content_database.dart';

/// The other tests use fresh in-memory databases, which drift creates itself
/// (user_version 0 -> onCreate). The shipped asset is different: it is built
/// by tool/seed_db/build_content_db.py and stamped with its own
/// `PRAGMA user_version`, which drift reads as its schema version. If that
/// stamp and ContentDatabase.schemaVersion disagree, opening throws on a real
/// device ("bumped the schema version ... without a migration strategy")
/// while every in-memory test still passes. This opens the real file.
void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  late Directory tmp;
  late ContentDatabase db;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kotoba_asset_test');
    final copy = File('${tmp.path}/content.sqlite');
    File('assets/seed/content.sqlite').copySync(copy.path);
    db = ContentDatabase.forTesting(NativeDatabase(copy));
  });

  tearDown(() async {
    await db.close();
    tmp.deleteSync(recursive: true);
  });

  test('shipped content.sqlite opens under the current schemaVersion', () async {
    final vocab = await db.select(db.vocab).get();
    final kanji = await db.select(db.kanji).get();

    expect(vocab, isNotEmpty);
    expect(kanji, isNotEmpty);
  });

  test('shipped asset carries the kanji components column with real data', () async {
    final kanji = await db.select(db.kanji).get();

    final ming = kanji.firstWhere((k) => k.character == '明');
    expect(ming.components, contains('日'));
    expect(ming.components, contains('月'));
  });
}
