import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../core/kana.dart';
import '../core/romaji_input.dart';
import 'dictionary_models.dart';
import 'study_session.dart' show KanjiComponent;

/// Must equal DICTIONARY_SCHEMA_VERSION in tool/seed_db/build_dictionary_db.py,
/// which stamps it into the asset as `PRAGMA user_version`. Bump both together.
/// There is no in-place migration: a mismatch discards the on-device copy and
/// inflates the new asset.
const dictionarySchemaVersion = 1;

/// Same contract for the example sentences file: must equal
/// SENTENCES_SCHEMA_VERSION in tool/seed_db/build_sentences_db.py.
/// 2: sentences carry an `everyday` flag (0 = harsh).
const sentencesSchemaVersion = 2;

/// And for the stroke order file: must equal STROKES_SCHEMA_VERSION in
/// tool/seed_db/build_strokes_db.py.
const strokesSchemaVersion = 1;

enum _PosKind { verb, adjective, noun, other }

/// How the UI obtains the dictionary: [DictionaryDatabase.openFromAssets] in
/// the app, a pre-inflated test file in tests.
typedef DictionaryLoader = Future<DictionaryDatabase> Function();

const _assetPath = 'assets/seed/dictionary.sqlite.gz';
const _fileName = 'kotoba_dictionary.sqlite';
const _sentencesAssetPath = 'assets/seed/sentences.sqlite.gz';
const _sentencesFileName = 'kotoba_sentences.sqlite';
const _strokesAssetPath = 'assets/seed/strokes.sqlite.gz';
const _strokesFileName = 'kotoba_strokes.sqlite';

/// The offline dictionary: all of JMdict plus all of KANJIDIC2, built offline
/// by tool/seed_db/build_dictionary_db.py.
///
/// It uses the `sqlite3` package directly rather than drift: the file is a
/// prebuilt read-only asset with FTS5 and WITHOUT ROWID tables, so there is no
/// schema for drift to own or migrate, and plain prepared statements are the
/// simplest honest fit. Queries are synchronous and fast (indexed lookups; the
/// slowest, English word search, is well under 100 ms), so they run on the UI
/// isolate.
class DictionaryDatabase {
  final Database _db;
  Map<String, String>? _tags;

  /// Whether the example sentences file is attached (as schema `ex`).
  final bool hasExamples;

  /// Whether the stroke order file is attached (as schema `sk`).
  final bool hasStrokes;

  /// The files this was opened from, so slow work (browse lists) can open
  /// its own read-only connection on a background isolate.
  final String _path;
  final String? _sentencesPath;

  DictionaryDatabase._(
    this._db, {
    required this.hasExamples,
    required this.hasStrokes,
    required String path,
    String? sentencesPath,
  })  : _path = path,
        _sentencesPath = sentencesPath;

  // Browse lists, kept once built: reopening a category is instant.
  final Map<String, BrowseIndex> _browseCache = {};
  List<int>? _sentenceOrderCache;

  /// [browse], but off the UI thread (a 30k-word list takes a moment on a
  /// budget phone) and cached for the life of this database.
  Future<BrowseIndex> browseInBackground(BrowseCategory category, {bool includeRare = false}) async {
    final key = '${category.name}:${includeRare && category.hasRare}';
    final cached = _browseCache[key];
    if (cached != null) return cached;
    final path = _path;
    final index = await Isolate.run(() {
      final db = DictionaryDatabase.openFile(path);
      try {
        return db.browse(category, includeRare: includeRare);
      } finally {
        db.close();
      }
    });
    return _browseCache[key] = index;
  }

  /// [sentenceOrder], off the UI thread and cached.
  Future<List<int>> sentenceOrderInBackground() async {
    final cached = _sentenceOrderCache;
    if (cached != null) return cached;
    if (!hasExamples) return const [];
    final path = _path, sentences = _sentencesPath;
    final order = await Isolate.run(() {
      final db = DictionaryDatabase.openFile(path, sentencesPath: sentences);
      try {
        return db.sentenceOrder();
      } finally {
        db.close();
      }
    });
    return _sentenceOrderCache = order;
  }

  /// Opens a ready-to-use (already inflated) dictionary file read-only, with
  /// the example sentences and stroke order files attached when their paths
  /// are given. They live in their own files (built separately, from Tatoeba
  /// and KanjiVG) but are queried through this one connection.
  factory DictionaryDatabase.openFile(String path, {String? sentencesPath, String? strokesPath}) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    // Each extra is optional: missing examples or strokes are a smaller loss
    // than no dictionary.
    bool attach(String? file, String schema) {
      if (file == null) return false;
      try {
        db.execute('ATTACH DATABASE ? AS $schema', [file]);
        return true;
      } on SqliteException {
        return false;
      }
    }

    final examples = attach(sentencesPath, 'ex');
    return DictionaryDatabase._(
      db,
      hasExamples: examples,
      hasStrokes: attach(strokesPath, 'sk'),
      path: path,
      sentencesPath: examples ? sentencesPath : null,
    );
  }

  /// Opens the on-device dictionary, first inflating it from the bundled
  /// asset if it's missing or from an older schema. The inflate is a few
  /// seconds (30 MB -> 73 MB), so call this when the Dictionary is first
  /// opened rather than at app launch.
  static Future<DictionaryDatabase> openFromAssets() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, _fileName));

    await _ensureInflated(_assetPath, file, dictionarySchemaVersion);

    // The extras are optional: if one can't be prepared, the dictionary still
    // opens, just without it.
    Future<String?> extra(String asset, String name, int version) async {
      try {
        final f = File(p.join(dir.path, name));
        await _ensureInflated(asset, f, version);
        return f.path;
      } catch (_) {
        return null;
      }
    }

    return DictionaryDatabase.openFile(
      file.path,
      sentencesPath: await extra(_sentencesAssetPath, _sentencesFileName, sentencesSchemaVersion),
      strokesPath: await extra(_strokesAssetPath, _strokesFileName, strokesSchemaVersion),
    );
  }

  /// Whether the dictionary and its extras are already inflated on this phone
  /// (so opening them is instant). Lets other screens use the dictionary when
  /// it's there without triggering the multi-second first-run inflate.
  static Future<bool> readyOnDisk() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      Future<bool> ready(String name, int version) async {
        final f = File(p.join(dir.path, name));
        return await f.exists() && isCurrentVersion(f.path, expected: version);
      }

      return await ready(_fileName, dictionarySchemaVersion) &&
          await ready(_sentencesFileName, sentencesSchemaVersion) &&
          await ready(_strokesFileName, strokesSchemaVersion);
    } catch (_) {
      return false;
    }
  }

  /// [char]'s strokes in writing order, as SVG path data on KanjiVG's 109x109
  /// grid; empty if there's no stroke data for it (or the file isn't there).
  List<String> strokes(String char) {
    if (!hasStrokes) return const [];
    final rows = _db.select('SELECT paths FROM sk.stroke WHERE ch = ?', [char]);
    if (rows.isEmpty) return const [];
    return (rows.first['paths'] as String).split('\n');
  }

  static Future<void> _ensureInflated(String asset, File file, int version) async {
    if (await file.exists() && !isCurrentVersion(file.path, expected: version)) {
      await file.delete();
    }
    if (!await file.exists()) {
      final data = await rootBundle.load(asset);
      await inflate(Stream.value(Uint8List.sublistView(data)), file);
    }
  }

  /// Inflates a gzipped dictionary stream to [dest]. Writes a `.part` file and
  /// renames it into place only when complete, so an interrupted inflate (app
  /// killed mid-write) can never leave a truncated file that looks current.
  static Future<void> inflate(Stream<List<int>> gzipped, File dest) async {
    final part = File('${dest.path}.part');
    if (await part.exists()) await part.delete();
    await gzipped.transform(gzip.decoder).pipe(part.openWrite());
    await part.rename(dest.path);
  }

  /// True if the SQLite file at [path] carries the [expected] schema version
  /// (the dictionary's, unless told otherwise).
  static bool isCurrentVersion(String path, {int expected = dictionarySchemaVersion}) {
    try {
      final db = sqlite3.open(path, mode: OpenMode.readOnly);
      try {
        return db.select('PRAGMA user_version').first['user_version'] == expected;
      } finally {
        db.dispose();
      }
    } on SqliteException {
      return false; // unreadable or not a database: treat as stale
    }
  }

  void close() => _db.dispose();

  // ---------------------------------------------------------------- tags

  /// code -> human description, e.g. hon -> "honorific or respectful
  /// (sonkeigo) language".
  Map<String, String> get tagDescriptions => _tags ??= {
        for (final r in _db.select('SELECT code, description FROM tag'))
          r['code'] as String: r['description'] as String,
      };

  /// The dictionary entry written [headword] and read [reading] (most common
  /// first if several), or null. Links study-deck words, which only know their
  /// spelling, to the dictionary.
  int? entryIdFor(String headword, String reading) {
    final rows = _db.select('''
      SELECT e.id FROM entry e
      WHERE e.id IN (SELECT entry_id FROM form WHERE text = ?1)
        AND e.id IN (SELECT entry_id FROM form WHERE text = ?2)
      ORDER BY e.common DESC, e.freq_rank
      LIMIT 1''', [headword, reading]);
    return rows.isEmpty ? null : rows.first['id'] as int;
  }

  // ------------------------------------------------------------ examples

  /// Up to [limit] example sentences using entry [entryId], best first
  /// (checked-good examples, then shorter ones). Empty if the entry has none
  /// or the sentences file isn't available.
  List<ExampleSentence> examples(int entryId, {int limit = 5}) {
    if (!hasExamples) return const [];
    final rows = _db.select('''
      SELECT s.id, s.jp, s.en, x.surface
      FROM ex.example x JOIN ex.sentence s ON s.id = x.sentence_id
      WHERE x.entry_id = ?
      ORDER BY x.rank
      LIMIT ?''', [entryId, limit]);
    return [
      for (final r in rows)
        ExampleSentence(
          id: r['id'] as int,
          japanese: r['jp'] as String,
          english: r['en'] as String,
          surface: r['surface'] as String,
        ),
    ];
  }

  // ----------------------------------------------------------- discover

  /// A word, a phrase, a sentence and a kanji to explore, the same for the
  /// same [seed] (the app passes the day, so the set changes daily; "show me
  /// others" passes another). Drawn from everyday material: common words
  /// written with kanji, common set expressions (JMdict `exp`), short example
  /// sentences of common words, and kanji taught in school grades 1-6.
  DailyPicks dailyPicks(int seed) {
    T? nth<T>(String from, int salt, T Function(Row) read, {String columns = 'e.id'}) {
      final count = _db.select('SELECT count(*) AS n $from').first['n'] as int;
      if (count == 0) return null;
      final rows = _db.select('SELECT $columns $from LIMIT 1 OFFSET ?', [_mix(seed, salt) % count]);
      return rows.isEmpty ? null : read(rows.first);
    }

    SearchHit? hit(String from, int salt) => nth(from, salt, _hit, columns: _hitColumns);

    final word = hit(
      'FROM entry e WHERE e.common = 1 AND e.freq_rank <= 24 AND e.headword != e.reading ORDER BY e.id',
      1,
    );
    final phrase = hit(
      "FROM entry e JOIN sense s0 ON s0.entry_id = e.id AND s0.idx = 0 "
      "WHERE e.common = 1 AND (',' || s0.pos || ',') LIKE '%,exp,%' ORDER BY e.id",
      2,
    );
    final sentence = !hasExamples
        ? null
        : nth(
            'FROM ex.example x JOIN ex.sentence t ON t.id = x.sentence_id JOIN entry e ON e.id = x.entry_id '
            'WHERE x.rank = 0 AND e.common = 1 AND t.everyday = 1 AND length(t.jp) BETWEEN 6 AND 18 '
            'ORDER BY x.entry_id',
            3,
            (r) => DailySentence(
              sentence: ExampleSentence(
                id: r['sid'] as int,
                japanese: r['jp'] as String,
                english: r['en'] as String,
                surface: r['surface'] as String,
              ),
              entryId: r['entry_id'] as int,
              headword: r['headword'] as String,
            ),
            columns: 'x.entry_id, e.headword, t.id AS sid, t.jp, t.en, x.surface',
          );
    final kanjiChar = nth(
      'FROM kanji_info WHERE grade BETWEEN 1 AND 6 ORDER BY character',
      4,
      (r) => r['character'] as String,
      columns: 'character',
    );
    return DailyPicks(
      word: word,
      phrase: phrase,
      sentence: sentence,
      kanji: kanjiChar == null ? null : kanji(kanjiChar),
    );
  }

  /// A well-spread non-negative number from a seed and a salt, so each
  /// pick (and each seed) lands somewhere unrelated to the last.
  static int _mix(int seed, int salt) {
    var x = (seed * 1000003 + salt * 7919) & 0x7fffffff;
    x ^= x >> 13;
    x = (x * 0x5bd1e995) & 0x7fffffff;
    x ^= x >> 15;
    return x;
  }

  // ------------------------------------------------------------- browse

  /// Where each category's entries come from: conditions on the entry (`e`)
  /// and its first sense (`s0`), using JMdict's own part-of-speech and usage
  /// tags. `,tag,` matching keeps `v1` from matching `v1-s` and so on.
  static String _browseWhere(BrowseCategory c) {
    String pos(String tag) => "(',' || s0.pos || ',') LIKE '%,$tag,%'";
    String misc(String tag) => "(',' || s0.misc || ',') LIKE '%,$tag,%'";
    return switch (c) {
      BrowseCategory.words => '1',
      BrowseCategory.nouns => pos('n'),
      BrowseCategory.verbs =>
        "(',' || s0.pos) GLOB '*,v[15kz]*' OR ${pos('vs-i')} OR ${pos('vs-s')}",
      BrowseCategory.iAdjectives => pos('adj-i'),
      BrowseCategory.naAdjectives => pos('adj-na'),
      BrowseCategory.adverbs => pos('adv'),
      BrowseCategory.phrases => pos('exp'),
      BrowseCategory.idioms => misc('yoji'),
      BrowseCategory.proverbs => misc('proverb'),
      BrowseCategory.onomatopoeia => misc('on-mim'),
      BrowseCategory.polite => '${misc('hon')} OR ${misc('hum')} OR ${misc('pol')}',
      BrowseCategory.casual => '${misc('col')} OR ${misc('sl')} OR ${misc('net-sl')}',
      BrowseCategory.loanwords => "e.headword = e.reading AND unicode(e.reading) BETWEEN 12449 AND 12538",
      BrowseCategory.counters => pos('ctr'),
      BrowseCategory.particles => pos('prt'),
      BrowseCategory.abbreviations => misc('abbr'),
    };
  }

  /// [category]'s entries in dictionary order (by reading, hiragana and
  /// katakana interfiled, が next to か), with where each kana row starts.
  /// Common words only unless [includeRare] (ignored where it doesn't apply).
  BrowseIndex browse(BrowseCategory category, {bool includeRare = false}) {
    final rare = includeRare && category.hasRare;
    final rows = _db.select('''
      SELECT e.id, e.reading FROM entry e
      JOIN sense s0 ON s0.entry_id = e.id AND s0.idx = 0
      WHERE (${_browseWhere(category)}) ${rare ? '' : 'AND e.common = 1'}''');
    final items = [for (final r in rows) (r['id'] as int, toHiragana(r['reading'] as String))]
      ..sort((a, b) {
        final byReading = a.$2.compareTo(b.$2);
        return byReading != 0 ? byReading : a.$1.compareTo(b.$1);
      });
    final sections = <(String, int)>[];
    final seen = <String>{};
    for (var i = 0; i < items.length; i++) {
      final row = kanaRow(items[i].$2);
      if (seen.add(row)) sections.add((row, i));
    }
    // Kana rows in dictionary order, everything else ('#') last.
    sections.sort((a, b) => kanaRowOrder.indexOf(a.$1).compareTo(kanaRowOrder.indexOf(b.$1)));
    return BrowseIndex(
      ids: [for (final it in items) it.$1],
      readings: [for (final it in items) it.$2],
      sections: sections,
    );
  }

  /// Search-result rows for [ids], in the same order.
  List<SearchHit> hitsFor(List<int> ids) {
    if (ids.isEmpty) return const [];
    final rows = _db.select(
      'SELECT $_hitColumns FROM entry e WHERE e.id IN (${List.filled(ids.length, '?').join(',')})',
      ids,
    );
    final byId = {for (final r in rows) r['id'] as int: _hit(r)};
    return [for (final id in ids) if (byId[id] case final h?) h];
  }

  /// Kanji in [group], most frequent first (those without a frequency last).
  List<KanjiBrief> kanjiIn(KanjiGroup group) {
    final rows = _db.select(
      'SELECT character, meanings FROM kanji_info '
      'WHERE grade IN (${List.filled(group.grades.length, '?').join(',')}) '
      'ORDER BY freq IS NULL, freq, character',
      group.grades,
    );
    return [
      for (final r in rows)
        KanjiBrief(
          character: r['character'] as String,
          meanings: (r['meanings'] as String).split(',').map((m) => m.trim()).take(2).join(', '),
        ),
    ];
  }

  /// Every example sentence, shortest (easiest) first: their ids. Page with
  /// [sentencesFor].
  List<int> sentenceOrder() {
    if (!hasExamples) return const [];
    // From 5 characters: the very shortest are mostly bare exclamations, and
    // 5+ starts on everyday phrases (知らない。 目が痛い。 無料です。).
    return [
      for (final r in _db.select(
        'SELECT t.id FROM ex.sentence t WHERE t.everyday = 1 AND length(t.jp) >= 5 ORDER BY length(t.jp), t.id',
      ))
        r['id'] as int,
    ];
  }

  // `everyday = 0` marks harsh sentences (vulgar/derogatory words, insults),
  // decided when the file is built (build_sentences_db.py). They're left out of
  // what a learner meets without asking (this list, Today); an entry's own
  // examples keep them, since you looked that word up.

  /// The sentences with [ids], in that order, each with the word it's the
  /// best example of (to open).
  List<DailySentence> sentencesFor(List<int> ids) {
    if (!hasExamples || ids.isEmpty) return const [];
    final rows = _db.select('''
      SELECT t.id, t.jp, t.en, x.entry_id, e.headword, x.surface
      FROM ex.sentence t
      JOIN ex.example x ON x.sentence_id = t.id
      JOIN entry e ON e.id = x.entry_id
      WHERE t.id IN (${List.filled(ids.length, '?').join(',')})
      ORDER BY x.rank, e.common DESC, e.freq_rank''', ids);
    final byId = <int, DailySentence>{};
    for (final r in rows) {
      byId.putIfAbsent(
        r['id'] as int,
        () => DailySentence(
          sentence: ExampleSentence(
            id: r['id'] as int,
            japanese: r['jp'] as String,
            english: r['en'] as String,
            surface: r['surface'] as String,
          ),
          entryId: r['entry_id'] as int,
          headword: r['headword'] as String,
        ),
      );
    }
    return [for (final id in ids) if (byId[id] case final s?) s];
  }

  // -------------------------------------------------------------- search

  /// Searches by Japanese (kanji or kana, exact then prefix) or English (exact
  /// meaning first, then word matches). Within each, common words and more
  /// frequent ones come first. Empty/whitespace queries return nothing.
  ///
  /// Typing Japanese in romaji works too ("taberu" finds 食べる): when an ASCII
  /// query of 3+ letters is also valid romaji, its kana readings are searched
  /// as well. Exact English meanings still come first, so a real English word
  /// that happens to be valid romaji ("sake", "tea") keeps its English results
  /// on top, with the Japanese readings right after.
  List<SearchHit> search(String query, {int limit = 30}) {
    // Punctuation around the query ("eat.", "eat?", "\"eat\"", "食べる。") isn't
    // part of what's being looked up, and left in it hides exact matches
    // ("eat." is no meaning, so only loose word matches came back). Inside
    // the query it stays ("it's", "t-shirt").
    final q = query.trim().replaceAll(_edgePunctuation, '');
    if (q.isEmpty) return const [];
    if (_containsJapanese(q)) return _searchJapanese(q, limit);
    final kana = q.length >= 3 ? kanaFromRomaji(q) : null;
    final fromRomaji = kana == null ? const <SearchHit>[] : _searchJapanese(kana, limit);
    return _searchEnglish(q, limit, between: fromRomaji);
  }

  /// Anything that isn't a letter or digit (in any script) at either end.
  static final _edgePunctuation = RegExp(r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$', unicode: true);

  static bool _containsJapanese(String s) => s.runes.any((r) =>
      (r >= 0x3040 && r <= 0x30FF) || // hiragana, katakana
      (r >= 0x3400 && r <= 0x4DBF) || // CJK extension A
      (r >= 0x4E00 && r <= 0x9FFF) || // CJK unified
      (r >= 0xFF66 && r <= 0xFF9F) || // half-width katakana
      r == 0x3005); // 々

  static const _hitColumns = '''
      e.id, e.headword, e.reading, e.common, e.freq_rank,
      (SELECT glosses FROM sense s WHERE s.entry_id = e.id AND s.idx = 0) AS preview,
      (SELECT misc FROM sense s WHERE s.entry_id = e.id AND s.idx = 0) AS misc''';

  SearchHit _hit(Row r) => SearchHit(
        id: r['id'] as int,
        headword: r['headword'] as String,
        reading: r['reading'] as String,
        common: (r['common'] as int) == 1,
        preview: (r['preview'] as String?) ?? '',
        tags: splitTags(r['misc'] as String?),
      );

  List<SearchHit> _searchJapanese(String q, int limit) {
    // Typing hiragana should find katakana words (てれび -> テレビ) and
    // vice versa, so search every kana variant of the query.
    final variants = {q, toHiragana(q), toKatakana(q)};
    final best = <int, (int, int, SearchHit)>{}; // id -> (exact, freq, hit)

    for (final v in variants) {
      final rows = _db.select('''
        SELECT $_hitColumns,
               MIN(CASE WHEN f.text = ?1 THEN 0 ELSE 1 END) AS exact
        FROM form f JOIN entry e ON e.id = f.entry_id
        WHERE f.text >= ?1 AND f.text < ?2
        GROUP BY e.id
        ORDER BY exact, e.common DESC, e.freq_rank, length(e.headword)
        LIMIT ?3''', [v, '$v￿', limit]);
      for (final r in rows) {
        final hit = _hit(r);
        final key = (r['exact'] as int, r['freq_rank'] as int, hit);
        final prev = best[hit.id];
        if (prev == null || key.$1 < prev.$1) best[hit.id] = key;
      }
    }

    final merged = best.values.toList()
      ..sort((a, b) {
        if (a.$1 != b.$1) return a.$1.compareTo(b.$1);
        if (a.$3.common != b.$3.common) return a.$3.common ? -1 : 1;
        if (a.$2 != b.$2) return a.$2.compareTo(b.$2);
        return a.$3.headword.length.compareTo(b.$3.headword.length);
      });
    return [for (final m in merged.take(limit)) m.$3];
  }

  List<SearchHit> _searchEnglish(String q, int limit, {List<SearchHit> between = const []}) {
    final results = <int, SearchHit>{};
    void add(Iterable<SearchHit> hits) {
      for (final h in hits) {
        results.putIfAbsent(h.id, () => h);
      }
    }

    // 1) Entries with this exact (normalised) meaning, e.g. "eat" finds
    //    entries whose gloss is "to eat". These are what the user means.
    final norm = normaliseGloss(q);
    if (norm.isNotEmpty) {
      // Fetch a generous pool and rank it here (see _rankExactMeaning); SQL
      // only has the coarse signals, and the rules need the gloss text.
      final rows = _db.select('''
        SELECT $_hitColumns, (e.headword = e.reading) AS kana_only
        FROM gloss g JOIN entry e ON e.id = g.entry_id
        WHERE g.norm = ?
        ORDER BY e.common DESC, e.freq_rank
        LIMIT ?''', [norm, limit * 4]);
      add(_rankExactMeaning(rows, norm).take(limit));
    }

    // 2) Whatever the caller wants between exact meanings and loose matches
    //    (romaji search puts the kana readings here).
    add(between);

    // 3) Then entries that merely mention the word(s): word match, with the
    //    last word as a prefix so results appear as you type.
    final match = _ftsQuery(q);
    if (match != null && results.length < limit) {
      final rows = _db.select('''
        SELECT $_hitColumns
        FROM gloss_fts f JOIN entry e ON e.id = f.rowid
        WHERE gloss_fts MATCH ?
        ORDER BY e.common DESC, e.freq_rank
        LIMIT ?''', [match, limit]);
      add(rows.map(_hit));
    }
    return results.values.take(limit).toList();
  }

  /// Orders entries that all have [norm] as one of their meanings so the one a
  /// learner means comes first. Newspaper frequency alone gets this wrong: it
  /// ranks 喫する above the everyday 食べる for "eat", and the loanword
  /// ビューティフル level with 綺麗 for "beautiful". So, in priority order:
  ///
  /// 1. common words before uncommon ones;
  /// 2. words written with kanji before kana-only ones (loanwords, mostly);
  /// 3. entries where [norm] is the first meaning of the first sense, then those
  ///    where it's a later meaning of it, then those where it's not in it;
  /// 4. entries with fewer meanings (more specific to this one);
  /// 5. newspaper frequency, as the last tiebreak.
  List<SearchHit> _rankExactMeaning(ResultSet rows, String norm) {
    final scored = <(List<num>, SearchHit)>[];
    for (final r in rows) {
      final hit = _hit(r);
      final glosses = hit.preview.isEmpty ? <String>[] : hit.preview.split('; ');
      final position = glosses.indexWhere((g) => normaliseGloss(g) == norm);
      final bucket = position == 0 ? 0 : (position > 0 ? 1 : 2);
      scored.add((
        [
          hit.common ? 0 : 1,
          (r['kana_only'] as int) == 1 ? 1 : 0,
          bucket,
          glosses.length,
          r['freq_rank'] as int,
        ],
        hit,
      ));
    }
    scored.sort((a, b) {
      for (var i = 0; i < a.$1.length; i++) {
        final c = a.$1[i].compareTo(b.$1[i]);
        if (c != 0) return c;
      }
      return 0;
    });
    return [for (final s in scored) s.$2];
  }

  /// "to eat out" -> `to eat out*` (all words, last one a prefix); null when
  /// there's nothing searchable.
  static String? _ftsQuery(String q) {
    final words = RegExp(r'[a-z0-9]+')
        .allMatches(q.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    if (words.isEmpty) return null;
    // Quote each word (so none can be read as FTS syntax); prefix the last.
    return [
      for (var i = 0; i < words.length; i++) '"${words[i]}"${i == words.length - 1 ? '*' : ''}',
    ].join(' ');
  }

  /// The same normalisation tool/seed_db/build_dictionary_db.py applies to
  /// every gloss when indexing: "to eat (a meal)" -> "eat". Lookups only match
  /// if both sides normalise identically.
  static String normaliseGloss(String g) {
    var s = g.replaceAll(RegExp(r'\([^)]*\)'), '').trim().toLowerCase();
    s = s.replaceFirst(RegExp(r'^(to|a|an|the) '), '');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  // --------------------------------------------------------------- entry

  /// A full entry (all forms and senses), or null for an unknown id.
  DictionaryEntry? entry(int id) {
    final head = _db.select(
      'SELECT id, headword, reading, common FROM entry WHERE id = ?',
      [id],
    );
    if (head.isEmpty) return null;
    final h = head.first;

    final forms = [
      for (final r in _db.select(
        'SELECT text, kind, common, info FROM form WHERE entry_id = ? ORDER BY kind, common DESC, text',
        [id],
      ))
        EntryForm(
          text: r['text'] as String,
          isKanji: (r['kind'] as int) == 0,
          common: (r['common'] as int) == 1,
          info: splitTags(r['info'] as String?),
        ),
    ];

    final seeAlso = <int, List<String>>{};
    final antonyms = <int, List<String>>{};
    for (final r in _db.select(
      'SELECT sense_idx, kind, target FROM xref WHERE entry_id = ? ORDER BY sense_idx, target',
      [id],
    )) {
      final into = r['kind'] == 'ant' ? antonyms : seeAlso;
      (into[r['sense_idx'] as int] ??= []).add(r['target'] as String);
    }

    final senses = [
      for (final r in _db.select(
        'SELECT idx, pos, misc, field, dial, note, only_forms, glosses FROM sense WHERE entry_id = ? ORDER BY idx',
        [id],
      ))
        EntrySense(
          index: r['idx'] as int,
          pos: splitTags(r['pos'] as String?),
          misc: splitTags(r['misc'] as String?),
          field: splitTags(r['field'] as String?),
          dialect: splitTags(r['dial'] as String?),
          note: r['note'] as String,
          onlyForms: splitTags(r['only_forms'] as String?),
          glosses: (r['glosses'] as String).split('; '),
          seeAlso: seeAlso[r['idx'] as int] ?? const [],
          antonyms: antonyms[r['idx'] as int] ?? const [],
        ),
    ];

    return DictionaryEntry(
      id: id,
      headword: h['headword'] as String,
      reading: h['reading'] as String,
      common: (h['common'] as int) == 1,
      forms: forms,
      senses: senses,
    );
  }

  // -------------------------------------------------------- alternatives

  /// "Other ways to say it": other entries that share a meaning with [entry],
  /// each classified by register using the tags of the *sense that shares the
  /// meaning* (頂く is humble for "to eat", though its other senses, "to
  /// receive", say nothing of the sort). Returned in display order: neutral,
  /// polite, honorific, humble, formal, casual, slang, rude; at most
  /// [perRegister] per register, common words first. Archaic words are left
  /// out unless [includeArchaic].
  ///
  /// This is derived from JMdict's own tags, so it's only as good as they are:
  /// it can include the odd loosely-related word (認める for "to eat").
  List<Alternative> alternativesFor(
    DictionaryEntry entry, {
    bool includeArchaic = false,
    int perRegister = 5,
  }) {
    // The meanings this entry is mainly about: its main sense's first two
    // glosses and the next sense's first. Going further down pulls in loosely
    // related words (美しい's third gloss, "lovely", matches 結構, 憎い, ...).
    final targets = <String>{};
    for (var i = 0; i < entry.senses.length && i < 2; i++) {
      for (final g in entry.senses[i].glosses.take(i == 0 ? 2 : 1)) {
        final n = normaliseGloss(g);
        if (n.isNotEmpty) targets.add(n);
      }
    }
    if (targets.isEmpty) return const [];

    // The gloss index drops a leading "to", so the verb "to die" and the noun
    // "die" (dice) look identical. For verbs and adjectives, only accept
    // alternatives of the same kind.
    final targetKind = _posKind(entry.senses.first.pos);
    final mustMatchKind = targetKind == _PosKind.verb || targetKind == _PosKind.adjective;

    final candidates = _db.select('''
      SELECT e.id, e.headword, e.reading, e.common, e.freq_rank
      FROM gloss g JOIN entry e ON e.id = g.entry_id
      WHERE g.norm IN (${List.filled(targets.length, '?').join(',')}) AND e.id != ?
      GROUP BY e.id
      ORDER BY e.common DESC, e.freq_rank
      LIMIT 150''', [...targets, entry.id]);

    final perRegisterCount = <Register, int>{};
    final out = <(int, Alternative)>[]; // (freq_rank, alt)
    for (final c in candidates) {
      final id = c['id'] as int;

      // Classify by the first sense that actually shares the meaning.
      String? shared;
      List<String> tags = const [];
      for (final s in _db.select(
        'SELECT pos, misc, glosses FROM sense WHERE entry_id = ? ORDER BY idx',
        [id],
      )) {
        final match = (s['glosses'] as String)
            .split('; ')
            .firstWhere((g) => targets.contains(normaliseGloss(g)), orElse: () => '');
        if (match.isEmpty) continue;
        if (mustMatchKind && _posKind(splitTags(s['pos'] as String?)) != targetKind) continue;
        shared = match;
        tags = splitTags(s['misc'] as String?);
        break;
      }
      if (shared == null) continue;

      final register = Register.classify(tags);
      if (register == Register.archaic && !includeArchaic) continue;
      final n = perRegisterCount[register] = (perRegisterCount[register] ?? 0) + 1;
      if (n > perRegister) continue;

      out.add((
        c['freq_rank'] as int,
        Alternative(
          id: id,
          headword: c['headword'] as String,
          reading: c['reading'] as String,
          common: (c['common'] as int) == 1,
          register: register,
          tags: tags,
          sharedGloss: shared,
        ),
      ));
    }

    out.sort((a, b) {
      final byRegister = a.$2.register.index.compareTo(b.$2.register.index);
      if (byRegister != 0) return byRegister;
      if (a.$2.common != b.$2.common) return a.$2.common ? -1 : 1;
      return a.$1.compareTo(b.$1);
    });
    return [for (final o in out) o.$2];
  }

  /// Coarse part-of-speech kind from JMdict codes (v1, v5r, vs-i, adj-i, adj-na,
  /// n, n-suf, exp, int, ...). Anything that isn't clearly a verb, adjective or
  /// noun is `other`.
  static _PosKind _posKind(List<String> pos) {
    if (pos.any((p) => p.startsWith('v'))) return _PosKind.verb;
    if (pos.any((p) => p.startsWith('adj'))) return _PosKind.adjective;
    if (pos.any((p) => p == 'n' || p.startsWith('n-'))) return _PosKind.noun;
    return _PosKind.other;
  }

  // --------------------------------------------------------------- kanji

  /// A single kanji's details, or null if KANJIDIC2 doesn't list it.
  KanjiDetail? kanji(String character) {
    final rows = _db.select(
      'SELECT character, meanings, onyomi, kunyomi, grade, strokes, freq, components '
      'FROM kanji_info WHERE character = ?',
      [character],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    final components = r['components'] as String;
    return KanjiDetail(
      character: r['character'] as String,
      meanings: r['meanings'] as String,
      onyomi: r['onyomi'] as String,
      kunyomi: r['kunyomi'] as String,
      grade: r['grade'] as int?,
      strokes: r['strokes'] as int?,
      frequency: r['freq'] as int?,
      components: components.isEmpty
          ? const []
          : [
              for (final e in jsonDecode(components) as List<dynamic>)
                KanjiComponent.fromJson(e as Map<String, dynamic>),
            ],
    );
  }

  /// Words written with [character], most common first. This scans every
  /// written form (SQLite can't index "contains"), so call it for a kanji
  /// page, not as you type.
  List<SearchHit> wordsWithKanji(String character, {int limit = 20}) {
    final rows = _db.select('''
      SELECT $_hitColumns
      FROM form f JOIN entry e ON e.id = f.entry_id
      WHERE f.kind = 0 AND instr(f.text, ?) > 0
      GROUP BY e.id
      ORDER BY e.common DESC, e.freq_rank, length(e.headword)
      LIMIT ?''', [character, limit]);
    return [for (final r in rows) _hit(r)];
  }
}
