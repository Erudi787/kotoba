// Plain data classes for the offline dictionary (see dictionary_database.dart
// and tool/seed_db/build_dictionary_db.py for where the data comes from).

import 'study_session.dart' show KanjiComponent;

/// Splits a comma-separated tag column ("hon,pol") into codes; empty -> [].
List<String> splitTags(String? s) =>
    (s == null || s.isEmpty) ? const [] : s.split(',').where((t) => t.isNotEmpty).toList();

/// How a word sits on the formal / casual / slang spectrum, for "other ways to
/// say it". Neutral is JMdict's untagged default: the everyday standard word.
/// Declared in the order a learner wants them listed: standard first, then
/// politer registers, then casual and rude, with archaic last.
enum Register {
  neutral('Everyday'),
  polite('Polite'),
  honorific('Honorific'),
  humble('Humble'),
  formal('Formal / written'),
  casual('Casual'),
  slang('Slang'),
  rude('Rude / vulgar'),
  archaic('Archaic');

  final String label;
  const Register(this.label);

  /// Picks one register from a sense's tag codes. Archaic wins (so it can be
  /// hidden), then the harshest register, then the politer ones.
  /// Non-register tags (uk, abbr, ...) are ignored.
  static Register classify(Iterable<String> tags) {
    final t = tags.toSet();
    if (t.any(const {'arch', 'obs', 'dated'}.contains)) return archaic;
    if (t.any(const {'vulg', 'derog', 'X'}.contains)) return rude;
    if (t.any(const {'sl', 'net-sl'}.contains)) return slang;
    if (t.any(const {'col', 'fam', 'male', 'fem'}.contains)) return casual;
    if (t.contains('hon')) return honorific;
    if (t.contains('hum')) return humble;
    if (t.contains('pol')) return polite;
    if (t.contains('form')) return formal;
    return neutral;
  }
}

/// Another word that can express the same meaning, with how it sits
/// register-wise ("頂く: humble, for 'to eat'").
class Alternative {
  final int id;
  final String headword;
  final String reading;
  final bool common;
  final Register register;

  /// The register/usage tags of the specific sense that shares the meaning.
  final List<String> tags;

  /// The shared meaning, as JMdict words it ("to eat").
  final String sharedGloss;

  const Alternative({
    required this.id,
    required this.headword,
    required this.reading,
    required this.common,
    required this.register,
    required this.tags,
    required this.sharedGloss,
  });
}

/// A real sentence using a word, with its English translation, from Tatoeba
/// (CC BY 2.0 FR). [surface] is the word as it appears in [japanese]
/// (conjugated: 食べた for 食べる), for highlighting; it may not be found
/// verbatim, in which case nothing is highlighted.
class ExampleSentence {
  final int id;
  final String japanese;
  final String english;
  final String surface;

  const ExampleSentence({
    required this.id,
    required this.japanese,
    required this.english,
    required this.surface,
  });
}

/// Ways to browse the dictionary like a book: by kind of word, in
/// dictionary (あいうえお) order. Classified by each entry's first sense, the
/// way JMdict tags it.
enum BrowseCategory {
  words('Words', 'Every common word'),
  nouns('Nouns', 'Things, people, places, ideas'),
  verbs('Verbs', 'Doing words: 食べる, 行く, 話す'),
  iAdjectives('い-adjectives', 'Describing words ending in い: 高い, 新しい'),
  naAdjectives('な-adjectives', 'Describing words that take な: 静か, 便利'),
  adverbs('Adverbs', 'How, when, how much: とても, もう, ゆっくり'),
  phrases('Phrases', 'Set expressions: お疲れ様です, 何とか'),
  idioms('Four-character idioms', '四字熟語: 一石二鳥'),
  proverbs('Proverbs', 'Sayings: 猿も木から落ちる'),
  onomatopoeia('Onomatopoeia', 'Sound and feeling words: どきどき, ぺらぺら'),
  polite('Polite & honorific', 'Respectful and humble words'),
  casual('Casual & slang', 'Spoken, informal words'),
  loanwords('Loanwords', 'Katakana words from other languages'),
  counters('Counters', 'Counting words: 本, 枚, 匹'),
  particles('Particles', 'Small grammar words: は, が, を, に'),
  abbreviations('Abbreviations', 'Shortened words: バイト, コンビニ');

  final String label;
  final String description;
  const BrowseCategory(this.label, this.description);

  /// Whether "include rare words" applies. The broadest lists stay common
  /// only (all of JMdict is 218k entries).
  bool get hasRare => this != words && this != loanwords;

  /// Categories with too few common entries to be worth a list start with
  /// rare ones included.
  bool get rareByDefault => this == proverbs;
}

/// A browse list in dictionary order: entry ids, each one's reading in
/// hiragana (the sort key), and where each kana row starts (あ, か, さ...).
class BrowseIndex {
  final List<int> ids;
  final List<String> readings;

  /// (row label, index of its first entry), in order; only rows that occur.
  final List<(String, int)> sections;

  const BrowseIndex({required this.ids, required this.readings, required this.sections});

  int get length => ids.length;
}

/// A kanji in a browse grid: the character and its first meanings.
class KanjiBrief {
  final String character;
  final String meanings;

  const KanjiBrief({required this.character, required this.meanings});
}

/// Kanji groups to browse, by when Japanese schoolchildren learn them.
enum KanjiGroup {
  grade1('Grade 1', [1]),
  grade2('Grade 2', [2]),
  grade3('Grade 3', [3]),
  grade4('Grade 4', [4]),
  grade5('Grade 5', [5]),
  grade6('Grade 6', [6]),
  secondary('Secondary school', [8]),
  names('Used in names', [9, 10]);

  final String label;
  final List<int> grades;
  const KanjiGroup(this.label, this.grades);
}

/// The kana row a hiragana reading files under in a Japanese dictionary
/// (が under か, ぱ under は, ゃ under や), or '#' for anything else.
String kanaRow(String hiragana) {
  if (hiragana.isEmpty) return '#';
  final c = hiragana[0];
  for (final (row, members) in _kanaRows) {
    if (members.contains(c)) return row;
  }
  return '#';
}

const kanaRowOrder = ['あ', 'か', 'さ', 'た', 'な', 'は', 'ま', 'や', 'ら', 'わ', '#'];

const _kanaRows = [
  ('あ', 'ぁあぃいぅうゔぇえぉお'),
  ('か', 'かがきぎくぐけげこごゕゖ'),
  ('さ', 'さざしじすずせぜそぞ'),
  ('た', 'ただちぢっつづてでとど'),
  ('な', 'なにぬねの'),
  ('は', 'はばぱひびぴふぶぷへべぺほぼぽ'),
  ('ま', 'まみむめも'),
  ('や', 'ゃやゅゆょよ'),
  ('ら', 'らりるれろ'),
  ('わ', 'ゎわゐゑをん'),
];

/// A real sentence for the Dictionary's "Today" set, with the word it's an
/// example of (tapping it opens that word).
class DailySentence {
  final ExampleSentence sentence;
  final int entryId;
  final String headword;

  const DailySentence({required this.sentence, required this.entryId, required this.headword});
}

/// What the Dictionary shows before you search: a word, a phrase, a sentence
/// and a kanji to explore. Any can be null (e.g. no sentences file).
class DailyPicks {
  final SearchHit? word;
  final SearchHit? phrase;
  final DailySentence? sentence;
  final KanjiDetail? kanji;

  const DailyPicks({this.word, this.phrase, this.sentence, this.kanji});

  bool get isEmpty => word == null && phrase == null && sentence == null && kanji == null;
}

/// One line in a list of search results.
class SearchHit {
  final int id;
  final String headword;
  final String reading;
  final bool common;

  /// The first sense's English meanings, "; "-joined.
  final String preview;

  /// The first sense's register/usage tag codes (hon, col, sl, ...).
  final List<String> tags;

  const SearchHit({
    required this.id,
    required this.headword,
    required this.reading,
    required this.common,
    required this.preview,
    required this.tags,
  });
}

/// A written form of an entry: a kanji spelling or a kana reading.
class EntryForm {
  final String text;
  final bool isKanji;
  final bool common;

  /// Orthography/reading notes, as tag codes (ateji, ik, oK, ...).
  final List<String> info;

  const EntryForm({
    required this.text,
    required this.isKanji,
    required this.common,
    required this.info,
  });
}

class EntrySense {
  final int index;

  /// Part-of-speech codes (n, v1, adj-i, ...), inherited from the previous
  /// sense when JMdict leaves them out.
  final List<String> pos;

  /// Register and usage tags: hon, hum, pol, col, sl, vulg, uk, arch, ...
  /// A sense with none of the register ones is neutral.
  final List<String> misc;
  final List<String> field;
  final List<String> dialect;

  /// JMdict's free-text usage note ("sometimes used for zero").
  final String note;

  /// Restrictions: this sense only applies to these written forms.
  final List<String> onlyForms;
  final List<String> glosses;

  /// Cross-references ("see also") and antonyms, as JMdict's raw text
  /// ("丸・まる・1").
  final List<String> seeAlso;
  final List<String> antonyms;

  const EntrySense({
    required this.index,
    required this.pos,
    required this.misc,
    required this.field,
    required this.dialect,
    required this.note,
    required this.onlyForms,
    required this.glosses,
    required this.seeAlso,
    required this.antonyms,
  });
}

/// Everything the dictionary knows about one kanji (KANJIDIC2 + KRADFILE).
class KanjiDetail {
  final String character;
  final String meanings;
  final String onyomi;
  final String kunyomi;

  /// Japanese school grade it's taught in (1-6, 8 = rest of the jouyou set,
  /// 9-10 = names), or null.
  final int? grade;
  final int? strokes;

  /// Newspaper-frequency rank, 1 = most common, or null.
  final int? frequency;

  /// Its visual components with their own meanings and readings.
  final List<KanjiComponent> components;

  const KanjiDetail({
    required this.character,
    required this.meanings,
    required this.onyomi,
    required this.kunyomi,
    required this.grade,
    required this.strokes,
    required this.frequency,
    required this.components,
  });
}

class DictionaryEntry {
  final int id;
  final String headword;
  final String reading;
  final bool common;
  final List<EntryForm> forms;
  final List<EntrySense> senses;

  const DictionaryEntry({
    required this.id,
    required this.headword,
    required this.reading,
    required this.common,
    required this.forms,
    required this.senses,
  });

  List<EntryForm> get kanjiForms => forms.where((f) => f.isKanji).toList();
  List<EntryForm> get readingForms => forms.where((f) => !f.isKanji).toList();
}
