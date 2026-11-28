import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/dictionary_models.dart';

/// These run against the real shipped assets/seed/dictionary.sqlite.gz (inflated
/// once into a temp dir), the same way content_asset_test.dart does for the
/// study content: an in-memory fake would pass while the real file, or the
/// schema-version stamp on it, drifted from the Dart code.
void main() {
  late Directory tmp;
  late DictionaryDatabase db;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('kotoba_dict_test');
    final file = File('${tmp.path}/dictionary.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), file);
    final sentences = File('${tmp.path}/sentences.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/sentences.sqlite.gz').openRead(), sentences);
    db = DictionaryDatabase.openFile(file.path, sentencesPath: sentences.path);
  });

  tearDownAll(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  List<String> heads(String q, {int limit = 30}) =>
      db.search(q, limit: limit).map((h) => h.headword).toList();

  group('the shipped file', () {
    test('carries the schema version the Dart code expects', () {
      expect(DictionaryDatabase.isCurrentVersion('${tmp.path}/dictionary.sqlite'), isTrue);
    });

    test('has the full dictionary, not a stub', () {
      final raw = sqlite3.open('${tmp.path}/dictionary.sqlite', mode: OpenMode.readOnly);
      addTearDown(raw.dispose); // an open handle would block deleting the temp dir on Windows
      final count = raw.select('SELECT count(*) AS n FROM entry').first['n'] as int;
      expect(count, greaterThan(200000));
    });

    test('a stale or unreadable file is treated as not current', () {
      final stale = File('${tmp.path}/stale.sqlite');
      sqlite3.open(stale.path)
        ..execute('PRAGMA user_version = 0')
        ..execute('CREATE TABLE t (x)')
        ..dispose();
      expect(DictionaryDatabase.isCurrentVersion(stale.path), isFalse);

      final garbage = File('${tmp.path}/garbage.sqlite')..writeAsStringSync('not a database');
      expect(DictionaryDatabase.isCurrentVersion(garbage.path), isFalse);
      expect(DictionaryDatabase.isCurrentVersion('${tmp.path}/missing.sqlite'), isFalse);
    });

    test('inflate writes the file and leaves no .part behind', () async {
      final src = File('${tmp.path}/tiny.gz')
        ..writeAsBytesSync(gzip.encode('hello'.codeUnits));
      final dest = File('${tmp.path}/tiny.out');
      await DictionaryDatabase.inflate(src.openRead(), dest);
      expect(dest.readAsStringSync(), 'hello');
      expect(File('${dest.path}.part').existsSync(), isFalse);
    });
  });

  group('search by Japanese', () {
    test('a written form finds its entry first', () {
      expect(heads('食べる').first, '食べる');
    });

    test('a reading finds the word, common spelling first', () {
      expect(heads('たべる').first, '食べる');
    });

    test('a prefix finds words that start with it', () {
      expect(heads('食べ', limit: 10), contains('食べる'));
    });

    test('hiragana finds katakana words and the reverse', () {
      expect(heads('てれび', limit: 10), contains('テレビ'));
      expect(heads('テレビ').first, 'テレビ');
    });

    test('an exact match outranks a longer word that merely starts with it', () {
      // 食 itself before 食堂, 食事, ...
      expect(heads('食').first, '食');
    });

    test('hits carry a reading, a meaning preview and register tags', () {
      final hit = db.search('召し上がる').first;
      expect(hit.reading, 'めしあがる');
      expect(hit.preview.toLowerCase(), contains('eat'));
      expect(hit.tags, contains('hon'));
    });
  });

  group('search by English', () {
    test('a plain word finds entries whose meaning is exactly that', () {
      expect(heads('eat'), contains('食べる'));
      expect(heads('to eat'), contains('食べる'));
    });

    test('the everyday word comes first, not whatever the newspaper corpus favours', () {
      // JMdict's frequency bands come from newspapers, which rank 喫する (nf18)
      // above 食べる (nf25). The ranking must not.
      expect(heads('eat').first, '食べる');
      expect(heads('eat').indexOf('食べる'), lessThan(heads('eat').indexOf('喫する')));
    });

    test('a kanji-written word beats a loanword for the same meaning', () {
      final beautiful = heads('beautiful');
      expect(beautiful.first, '美しい');
      expect(beautiful.indexOf('綺麗'), lessThan(beautiful.indexOf('ビューティフル')));
      expect(beautiful.indexOf('綺麗'), lessThan(beautiful.indexOf('シャン')));
    });

    test('simple lookups still land where they should', () {
      expect(heads('cat').first, '猫');
      expect(heads('rain').first, '雨');
      expect(heads('school').first, '学校');
    });

    test('exact meanings come before looser word matches', () {
      // "umbrella" the word, not things that merely mention one.
      expect(heads('umbrella', limit: 5), contains('傘'));
    });

    test('a prefix works while typing', () {
      expect(heads('umbrel'), contains('傘'));
    });

    test('several words must all match', () {
      final results = db.search('rain umbrella');
      expect(results, isNotEmpty);
      for (final r in results) {
        expect(r.preview.toLowerCase().contains('rain') || r.preview.toLowerCase().contains('umbrella'), isTrue);
      }
    });

    test('nonsense and syntax characters are safe, not errors', () {
      expect(db.search('zzzzqqqqxx'), isEmpty);
      for (final q in ['eat" OR "', 'eat*', '(eat', 'a AND', 'NEAR(', "it's", '--', '"']) {
        expect(() => db.search(q), returnsNormally, reason: q);
      }
    });
  });

  group('search by romaji', () {
    test('typing Japanese on an English keyboard finds the word', () {
      expect(heads('taberu').first, '食べる');
      expect(heads('nomu'), contains('飲む'));
      expect(heads('gakkou').first, '学校');
      expect(heads('sensei'), contains('先生'));
    });

    test('works while typing (prefix) and with any case', () {
      expect(heads('tabe'), contains('食べる'));
      expect(heads('TABERU').first, '食べる');
    });

    test('kunrei-style and doubled-consonant spellings work', () {
      expect(heads('matcha'), contains('抹茶'));
      expect(heads('mattya'), contains('抹茶'));
    });

    test('a real English word keeps its English meaning first, Japanese reading after', () {
      // "rain" is also valid romaji (らいん); the English match leads.
      final rain = heads('rain');
      expect(rain.first, '雨');
      expect(rain, contains('ライン'));
      expect(rain.indexOf('雨'), lessThan(rain.indexOf('ライン')));
    });

    test('under 3 letters is never treated as romaji', () {
      // "ka" would otherwise flood the list with every か-word.
      expect(heads('ka'), isNot(contains('蚊')));
    });

    test('English searches that are not romaji are unchanged', () {
      expect(heads('eat').first, '食べる');
      expect(heads('school').first, '学校');
    });
  });

  group('example sentences', () {
    int idOf(String headword) => db.search(headword).firstWhere((h) => h.headword == headword).id;

    test('the shipped sentences file carries the expected schema version', () {
      expect(
        DictionaryDatabase.isCurrentVersion('${tmp.path}/sentences.sqlite', expected: sentencesSchemaVersion),
        isTrue,
      );
      expect(db.hasExamples, isTrue);
    });

    test('a common word has a few, each with an English translation', () {
      final ex = db.examples(idOf('学校'));
      expect(ex.length, inInclusiveRange(3, 5));
      for (final e in ex) {
        expect(e.japanese, contains('学校'));
        expect(e.english, isNotEmpty);
      }
    });

    test('verbs find their conjugated forms, with the form to highlight', () {
      final ex = db.examples(idOf('食べる'));
      expect(ex, isNotEmpty);
      for (final e in ex) {
        expect(e.japanese, contains(e.surface), reason: e.japanese);
      }
      expect(ex.map((e) => e.surface).toSet().length, greaterThan(1), reason: 'not only the dictionary form');
    });

    test('limit is respected, and an unknown entry has none', () {
      expect(db.examples(idOf('学校'), limit: 2).length, 2);
      expect(db.examples(-1), isEmpty);
    });

    test('without the sentences file the dictionary still works, just without examples', () {
      final plain = DictionaryDatabase.openFile('${tmp.path}/dictionary.sqlite');
      addTearDown(plain.close);
      expect(plain.hasExamples, isFalse);
      expect(plain.examples(idOf('学校')), isEmpty);
      expect(plain.search('school'), isNotEmpty);
    });
  });

  group('punctuation around a query', () {
    test('is ignored, so "eat." finds the same as "eat"', () {
      final plain = heads('eat');
      for (final q in ['eat.', 'eat?', 'eat!', '"eat"', ' eat. ', '(eat)', '...eat']) {
        expect(heads(q), plain, reason: q);
      }
    });

    test('works for Japanese and romaji too', () {
      expect(heads('食べる。').first, '食べる');
      expect(heads('「食べる」').first, '食べる');
      expect(heads('taberu?').first, '食べる');
    });

    test('inside a query it stays, and punctuation alone finds nothing', () {
      expect(() => db.search("it's"), returnsNormally);
      expect(heads('T-shirt'), isNotEmpty);
      for (final q in ['.', '...', '?!', '。']) {
        expect(db.search(q), isEmpty, reason: q);
      }
    });
  });

  test('empty and whitespace-only queries return nothing', () {
    expect(db.search(''), isEmpty);
    expect(db.search('   '), isEmpty);
  });

  test('limit is respected', () {
    expect(db.search('a', limit: 5).length, lessThanOrEqualTo(5));
    expect(db.search('か', limit: 7).length, lessThanOrEqualTo(7));
  });

  group('entry', () {
    test('a full entry has forms, senses, parts of speech and meanings', () {
      final id = db.search('食べる').first.id;
      final e = db.entry(id)!;

      expect(e.headword, '食べる');
      expect(e.reading, 'たべる');
      expect(e.common, isTrue);
      expect(e.kanjiForms.map((f) => f.text), contains('食べる'));
      expect(e.readingForms.map((f) => f.text), contains('たべる'));
      expect(e.senses, isNotEmpty);
      expect(e.senses.first.glosses, contains('to eat'));
      expect(e.senses.first.pos, contains('v1'));
    });

    test('register tags come through, with a human description', () {
      final e = db.entry(db.search('召し上がる').first.id)!;
      expect(e.senses.first.misc, contains('hon'));
      expect(db.tagDescriptions['hon'], contains('honorific'));
      expect(db.tagDescriptions['v1'], isNotNull);
    });

    test('cross-references and usage notes are attached to their sense', () {
      // Find any entry that has a usage note and one with a see-also; both
      // exist in JMdict, so this guards the xref/note plumbing, not specific words.
      final raw = sqlite3.open('${tmp.path}/dictionary.sqlite', mode: OpenMode.readOnly);
      addTearDown(raw.dispose);
      final noteId = raw.select("SELECT entry_id FROM sense WHERE note != '' LIMIT 1").first['entry_id'] as int;
      final xrefId = raw.select("SELECT entry_id FROM xref WHERE kind = 'xref' LIMIT 1").first['entry_id'] as int;

      expect(db.entry(noteId)!.senses.any((s) => s.note.isNotEmpty), isTrue);
      expect(db.entry(xrefId)!.senses.any((s) => s.seeAlso.isNotEmpty), isTrue);
    });

    test('an unknown id is null', () {
      expect(db.entry(-1), isNull);
    });
  });

  group('Register.classify', () {
    test('picks the right register from a sense\'s tags', () {
      expect(Register.classify([]), Register.neutral);
      expect(Register.classify(['uk', 'abbr']), Register.neutral, reason: 'non-register tags are ignored');
      expect(Register.classify(['hon']), Register.honorific);
      expect(Register.classify(['hum', 'pol']), Register.humble);
      expect(Register.classify(['pol']), Register.polite);
      expect(Register.classify(['form']), Register.formal);
      expect(Register.classify(['male', 'col']), Register.casual);
      expect(Register.classify(['sl']), Register.slang);
      expect(Register.classify(['net-sl']), Register.slang);
      expect(Register.classify(['vulg']), Register.rude);
    });

    test('archaic beats everything (so it can be hidden), rude beats casual', () {
      expect(Register.classify(['hon', 'arch']), Register.archaic);
      expect(Register.classify(['col', 'vulg']), Register.rude);
      expect(Register.classify(['col', 'sl']), Register.slang);
    });
  });

  group('alternativesFor', () {
    late DictionaryEntry eat;
    late List<Alternative> alts;

    setUpAll(() {
      eat = db.entry(db.search('食べる').first.id)!;
      alts = db.alternativesFor(eat);
    });

    Register? registerOf(String headword) {
      for (final a in alts) {
        if (a.headword == headword) return a.register;
      }
      return null;
    }

    test('"to eat" spans the whole formal-to-vulgar spectrum', () {
      expect(registerOf('召し上がる'), Register.honorific);
      expect(registerOf('頂く'), Register.humble, reason: 'by its "to eat" sense, not "to receive"');
      expect(registerOf('食う'), Register.casual);
      expect(registerOf('食らう'), Register.rude);
      expect(registerOf('食する'), Register.formal);
    });

    test('never includes the word itself, and hides archaic words by default', () {
      expect(alts.map((a) => a.id), isNot(contains(eat.id)));
      expect(alts.any((a) => a.register == Register.archaic), isFalse);
      expect(registerOf('食す'), isNull, reason: 'honorific but archaic');
      expect(
        db.alternativesFor(eat, includeArchaic: true).any((a) => a.register == Register.archaic),
        isTrue,
      );
    });

    test('is grouped in display order and capped per register', () {
      final order = alts.map((a) => a.register.index).toList();
      expect(order, [...order]..sort(), reason: 'neutral first, rude last');
      for (final r in Register.values) {
        expect(alts.where((a) => a.register == r).length, lessThanOrEqualTo(5));
      }
    });

    test('each carries the shared meaning and its own tags', () {
      final hum = alts.firstWhere((a) => a.headword == '頂く');
      expect(hum.sharedGloss.toLowerCase(), contains('eat'));
      expect(hum.tags, contains('hum'));
    });

    test('a word nothing else shares a meaning with yields nothing (and no crash)', () {
      const lonely = DictionaryEntry(
        id: -1,
        headword: 'x',
        reading: 'x',
        common: false,
        forms: [],
        senses: [],
      );
      expect(db.alternativesFor(lonely), isEmpty);
    });

    test('a verb is not matched by a noun that shares its English word', () {
      // "to die" the verb, not 賽 (a die, as in dice).
      final die = db.entry(db.search('死ぬ').first.id)!;
      final heads = db.alternativesFor(die).map((a) => a.headword).toList();
      expect(heads, isNot(contains('賽')));
      expect(heads, contains('くたばる'));
    });

    test('works for other meanings too: thanks', () {
      final thanks = db.entry(db.search('ありがとう').first.id)!;
      final regs = db.alternativesFor(thanks).map((a) => a.register).toSet();
      expect(regs, anyOf(contains(Register.polite), contains(Register.casual)));
    });
  });

  group('kanji', () {
    test('has meanings, readings, strokes, grade and frequency', () {
      final k = db.kanji('明')!;
      expect(k.meanings, contains('bright'));
      expect(k.onyomi, contains('メイ'));
      expect(k.kunyomi, contains('あか.るい'));
      expect(k.strokes, 8);
      expect(k.grade, 2);
      expect(k.frequency, isNotNull);
    });

    test('components carry their own meanings and readings', () {
      final k = db.kanji('明')!;
      final sun = k.components.firstWhere((c) => c.character == '日');
      expect(sun.meaning, 'day');
      expect(sun.onyomi, contains('ニチ'));
      expect(k.components.map((c) => c.character), contains('月'));
    });

    test('covers kanji outside the study deck, and atomic ones have no components', () {
      expect(db.kanji('鬱'), isNotNull);
      expect(db.kanji('一')!.components, isEmpty);
    });

    test('an unknown character is null', () {
      expect(db.kanji('a'), isNull);
      expect(db.kanji('😀'), isNull);
    });

    test('lists words that use it, common ones first, fast enough for a page load', () {
      final sw = Stopwatch()..start();
      final words = db.wordsWithKanji('明');
      sw.stop();
      expect(words.map((w) => w.headword), contains('明日'));
      expect(words.first.common, isTrue);
      expect(words.every((w) => w.headword.contains('明') || w.reading.isNotEmpty), isTrue);
      expect(sw.elapsedMilliseconds, lessThan(1500));
    });
  });

  test('normaliseGloss matches the build script (so lookups can line up)', () {
    expect(DictionaryDatabase.normaliseGloss('to eat (a meal)'), 'eat');
    expect(DictionaryDatabase.normaliseGloss('The Quick  Fox'), 'quick fox');
    expect(DictionaryDatabase.normaliseGloss('an umbrella'), 'umbrella');
    expect(DictionaryDatabase.normaliseGloss('  '), '');
  });
}
