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

  test('every word and kanji the app has ever shipped keeps its id (review history points at them)', () async {
    // content_ids_v4.tsv is the deck as it was when N3 was added: each row's id
    // and key. A rebuild that renumbers any of them would silently attach
    // people's review history to the wrong words, so none may move. (Extend
    // this with a newer fixture whenever the deck grows; never edit old rows.)
    final vocab = {for (final v in await db.select(db.vocab).get()) v.id: v};
    final kanji = {for (final k in await db.select(db.kanji).get()) k.id: k};
    final lines = File('test/fixtures/content_ids_v4.tsv').readAsLinesSync().where((l) => l.isNotEmpty);
    var checked = 0;
    for (final line in lines) {
      final f = line.split('\t');
      final id = int.parse(f[1]);
      if (f[0] == 'k') {
        expect(kanji[id]?.character, f[2], reason: 'kanji id $id');
      } else {
        final v = vocab[id];
        expect([v?.kanjiForm ?? '', v?.reading, v?.meaning], [f[2], f[3], f[4]], reason: 'vocab id $id');
      }
      checked++;
    }
    expect(checked, 9459, reason: '9,175 words + 284 kanji');
  });

  test('N3 was added: more kanji and words, in tiers, with new ids after the old ones', () async {
    final vocab = await db.select(db.vocab).get();
    final kanji = await db.select(db.kanji).get();
    expect(kanji.where((k) => k.jlptLevel == 'N5').length, 103);
    expect(kanji.where((k) => k.jlptLevel == 'N4').length, 181);
    expect(kanji.where((k) => k.jlptLevel == 'N3').length, 370);
    expect(vocab.where((v) => v.jlptLevel == 'N3').length, greaterThan(7000));
    expect(kanji.where((k) => k.jlptLevel == 'N3').every((k) => k.id > 284), isTrue);
    expect(vocab.where((v) => v.jlptLevel == 'N3').every((v) => v.id > 9175), isTrue);
    // Frequency like any other kanji; most break down into components (the few
    // that don't are basic radicals themselves: 王, 米, 馬, 竹...).
    final n3 = kanji.where((k) => k.jlptLevel == 'N3').toList();
    expect(n3.map((k) => k.character), containsAll(['政', '議', '党']));
    expect(n3.every((k) => k.frequencyRank != null), isTrue);
    final decomposed = n3.where((k) => k.components != '[]' && k.components.isNotEmpty).length;
    expect(decomposed, greaterThan(n3.length * 0.95));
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
