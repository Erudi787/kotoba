import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/study_session.dart';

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

  test('shipped asset carries parseable components with readings', () async {
    final kanji = await db.select(db.kanji).get();

    final ming = KanjiFact.fromRow(kanji.firstWhere((k) => k.character == '明'));
    expect(ming.components.map((c) => c.character), containsAll(['日', '月']));
    final sun = ming.components.firstWhere((c) => c.character == '日');
    expect(sun.meaning, 'day');
    expect(sun.onyomi, contains('ニチ'));

    // 門 (gate) isn't in the N5/N4 kanji table, but as a component of 間 it
    // still gets its readings, straight from KANJIDIC2.
    final aida = KanjiFact.fromRow(kanji.firstWhere((k) => k.character == '間'));
    final gate = aida.components.firstWhere((c) => c.character == '門');
    expect(gate.onyomi, contains('モン'));

    // Pure radical shapes have no reading of their own.
    final kyuu = KanjiFact.fromRow(kanji.firstWhere((k) => k.character == '休'));
    expect(kyuu.components.firstWhere((c) => c.character == '⺅').hasReading, isFalse);
  });

  test('shipped asset has frequency ranks, so day one is common words', () async {
    final vocab = await db.select(db.vocab).get();
    final kanji = await db.select(db.kanji).get();
    expect(vocab.every((v) => v.frequencyRank != null), isTrue);
    expect(kanji.every((k) => k.frequencyRank != null), isTrue);

    // The top frequency bands (1-3, the ~1,500 most common words) must hold real
    // everyday vocabulary, and not the kana-alphabetical oddities (Tシャツ,
    // あべこべ) that used to come first when new words went in raw id order.
    String word(VocabData v) => v.kanjiForm ?? v.reading;
    final common = vocab.where((v) => v.frequencyRank! <= 3).map(word).toSet();
    expect(common, containsAll(['学校', '会社', '家族']));
    // (Full-width Ｔ, as JMdict spells it.)
    expect(common, isNot(contains('Ｔシャツ')));
    expect(
      vocab.firstWhere((v) => word(v) == 'Ｔシャツ').frequencyRank,
      greaterThanOrEqualTo(49),
      reason: 'a loanword with only a gai tag is "common but unbanded"',
    );
  });

  test('every shipped components value parses', () async {
    for (final k in await db.select(db.kanji).get()) {
      expect(() => KanjiFact.fromRow(k), returnsNormally, reason: k.character);
    }
  });
}
