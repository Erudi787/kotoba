import 'dart:math';

import 'package:drift/drift.dart' show OrderingTerm, NullsOrder;

import 'content_database.dart';
import 'dictionary_database.dart';
import 'dictionary_models.dart';
import 'study_session.dart';

/// The quiz: short rounds over words you've already met in reviews. It's
/// practice, not a review: answers aren't logged and don't touch the streak.
/// The one link to scheduling is that a miss pulls that card forward so it's
/// due now ([StudySession.pullForward]); right answers change nothing.
enum QuestionKind {
  /// 食べる -> pick "to eat".
  meaning,

  /// "to eat" -> pick 食べる.
  word,

  /// 学校 -> pick がっこう (among lookalikes like がこう).
  reading,

  /// A real sentence with the word blanked out -> pick the word.
  sentence,

  /// "Which is the humble way to say 'to eat'?" -> pick 頂く.
  register,
}

/// Which kind of round to play. The multiple-choice modes are filters over
/// [QuestionKind]; matching and typing are their own formats.
enum QuizMode {
  mixed('Mixed', 'A bit of everything'),
  multipleChoice('Multiple choice', 'Meanings, words and readings'),
  fillGap('Fill the gap', 'Real sentences with a word missing'),
  register('Formal or casual', 'Polite, humble, casual and slang words'),
  misses('My misses', 'Words you got wrong in the last two weeks'),
  added('My added words', 'Words you added from the Dictionary'),
  matching('Matching', 'Pair each word with its meaning'),
  typing('Typing', 'Type the reading, in kana or romaji');

  final String label;
  final String description;
  const QuizMode(this.label, this.description);

  /// The question kinds a multiple-choice mode draws on (empty for the modes
  /// that aren't multiple choice).
  Set<QuestionKind> get kinds => switch (this) {
        mixed => QuestionKind.values.toSet(),
        multipleChoice => {QuestionKind.meaning, QuestionKind.word, QuestionKind.reading},
        fillGap => {QuestionKind.sentence},
        register => {QuestionKind.register},
        // Card-based kinds only: register answers aren't your cards.
        misses || added => {QuestionKind.meaning, QuestionKind.word, QuestionKind.reading, QuestionKind.sentence},
        matching || typing => const {},
      };

  /// Modes that need the dictionary (sentences or register data).
  bool get needsDictionary => this == fillGap || this == register;
}

class QuizQuestion {
  final QuestionKind kind;

  /// What to do, in small print above the prompt ("What does this mean?").
  final String instruction;

  /// The big thing to answer about.
  final String prompt;

  /// A smaller line under the prompt (a reading, or a sentence's
  /// translation), or null.
  final String? hint;

  final List<String> options;
  final int answer;

  /// Why each option is what it is ("That's 飲む (のむ)", "Missing the small
  /// っ", a word's register). Shown under an option when a hint crosses it
  /// out, and under every option once you've answered. Null where there's
  /// nothing useful to say (usually the right answer: [takeaway] covers it).
  final List<String?> explanations;

  /// The card this question is about, whose miss pulls it forward; null when
  /// the answer isn't one of your cards (register questions).
  final StudyItem? item;

  /// One line to remember it by, for the summary ("食べる (たべる): to eat").
  final String takeaway;

  const QuizQuestion({
    required this.kind,
    required this.instruction,
    required this.prompt,
    this.hint,
    required this.options,
    required this.answer,
    required this.explanations,
    required this.item,
    required this.takeaway,
  });

  String get correctOption => options[answer];
}

/// A wrong answer and why it's wrong.
typedef _Candidate = (String text, String? why);

/// Builds rounds. [dictionary] is optional: without it there are no sentence
/// or register questions, but the rest still works.
class QuizBuilder {
  final StudySession session;
  final ContentDatabase content;
  final DictionaryDatabase? dictionary;
  final Random _random;

  static const roundSize = 10;

  /// In a mixed round, at most this many register questions: they're about
  /// words you haven't studied, so they shouldn't crowd out the ones you have.
  static const maxRegisterQuestions = 2;

  QuizBuilder({required this.session, required this.content, this.dictionary, Random? random})
      : _random = random ?? Random();

  /// A multiple-choice round of up to [size] questions for [mode]; empty if
  /// you haven't met any words yet (or none suit the mode). Weaker cards
  /// (lower stability) are more likely to come up.
  ///
  /// [misses] ("vocab:12" keys) are the cards "My misses" draws from; "My
  /// added words" draws from words you added from the Dictionary. Wrong
  /// options still come from all your cards.
  Future<List<QuizQuestion>> buildRound({
    int size = roundSize,
    QuizMode mode = QuizMode.mixed,
    Set<String> misses = const {},
  }) async {
    assert(mode.kinds.isNotEmpty, '$mode is not a multiple-choice mode');
    final all = await session.metItems();
    final met = switch (mode) {
      QuizMode.misses => all.where((i) => misses.contains('${i.contentTypeLabel}:${i.contentId}')).toList(),
      QuizMode.added => all.where((i) => i.kind == ContentKind.user).toList(),
      _ => all,
    };
    if (met.isEmpty) return const [];
    final pools = await _Pools.load(content, all, _random);
    final registerCap = mode == QuizMode.mixed ? maxRegisterQuestions : size;

    final questions = <QuizQuestion>[];
    final used = <String>{}; // "contentType:id:kind", so nothing repeats exactly
    var registers = 0;

    for (final item in pick(met, size * 2)) {
      final kinds = _kindsFor(item).where(mode.kinds.contains).toList()..shuffle(_random);
      for (final kind in kinds) {
        final key = '${item.contentTypeLabel}:${item.contentId}:${kind.name}';
        if (used.contains(key)) continue;
        if (kind == QuestionKind.register && registers >= registerCap) continue;
        final q = _build(kind, item, pools);
        if (q == null) continue;
        used.add(key);
        if (kind == QuestionKind.register) registers++;
        questions.add(q);
        break;
      }
      if (questions.length >= size) break;
    }
    return questions;
  }

  /// [count] items, weaker cards first-ish. With fewer cards than that, cards
  /// repeat.
  List<StudyItem> pick(List<StudyItem> met, int count) {
    final weighted = [
      for (final m in met) (m, (m.state.stability + 0.5) * (0.5 + _random.nextDouble())),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final ordered = [for (final w in weighted) w.$1];
    return [for (var i = 0; i < count; i++) ordered[i % ordered.length]];
  }

  List<QuestionKind> _kindsFor(StudyItem item) {
    if (item.kind == ContentKind.kanji) return [QuestionKind.meaning, QuestionKind.word];
    return [
      QuestionKind.meaning,
      QuestionKind.word,
      if (item.headword != item.reading) QuestionKind.reading,
      if (dictionary != null) ...[QuestionKind.sentence, QuestionKind.register],
    ];
  }

  QuizQuestion? _build(QuestionKind kind, StudyItem item, _Pools pools) => switch (kind) {
        QuestionKind.meaning => _meaning(item, pools),
        QuestionKind.word => _word(item, pools),
        QuestionKind.reading => _reading(item, pools),
        QuestionKind.sentence => _sentence(item, pools),
        QuestionKind.register => _register(item),
      };

  // ---------------------------------------------------------------- kinds

  QuizQuestion? _meaning(StudyItem item, _Pools pools) {
    final correct = shortMeaning(item);
    final wrong = _distractors(correct, pools.meanings(item.kind == ContentKind.kanji));
    if (wrong == null) return null;
    return _question(
      kind: QuestionKind.meaning,
      instruction: 'What does this mean?',
      prompt: item.headword,
      hint: item.kind != ContentKind.kanji && item.reading != item.headword ? item.reading : null,
      correct: correct,
      wrong: wrong,
      item: item,
      takeaway: takeawayFor(item),
    );
  }

  QuizQuestion? _word(StudyItem item, _Pools pools) {
    final wrong = _distractors(item.headword, pools.headwords(item.kind == ContentKind.kanji));
    if (wrong == null) return null;
    return _question(
      kind: QuestionKind.word,
      instruction: 'Which one means this?',
      prompt: shortMeaning(item),
      correct: item.headword,
      wrong: wrong,
      item: item,
      takeaway: takeawayFor(item),
    );
  }

  QuizQuestion? _reading(StudyItem item, _Pools pools) {
    final lookalikes = [
      for (final e in readingLookalikes(item.reading).entries) (e.key, e.value),
    ]..shuffle(_random);
    final similar = pools.readings.where((r) => (r.$1.length - item.reading.length).abs() <= 1).toList()
      ..shuffle(_random);
    // Mostly near-misses (the point of the question), topped up with real
    // readings of other words.
    final wrong = _distractors(item.reading, [...lookalikes.take(2), ...similar, ...lookalikes.skip(2)]);
    if (wrong == null) return null;
    return _question(
      kind: QuestionKind.reading,
      instruction: 'How is this read?',
      prompt: item.headword,
      correct: item.reading,
      wrong: wrong,
      item: item,
      takeaway: takeawayFor(item),
    );
  }

  QuizQuestion? _sentence(StudyItem item, _Pools pools) {
    final dict = dictionary;
    if (dict == null) return null;
    final entryId = dict.entryIdFor(item.headword, item.reading);
    if (entryId == null) return null;
    // Only sentences using the word as written in the dictionary: with a
    // conjugated form the blank would give the answer's shape away, and the
    // options (dictionary forms) wouldn't fit it.
    final usable = [
      for (final e in dict.examples(entryId))
        if ((e.surface == item.headword || e.surface == item.reading) && e.japanese.contains(e.surface)) e,
    ];
    if (usable.isEmpty) return null;
    final ex = usable[_random.nextInt(usable.length)];

    final byReading = ex.surface != item.headword;
    final pool = byReading ? pools.readings : pools.headwords(false);
    final wrong = _distractors(ex.surface, pool.where((w) => !ex.japanese.contains(w.$1)));
    if (wrong == null) return null;
    return _question(
      kind: QuestionKind.sentence,
      instruction: 'Which word fills the gap?',
      prompt: ex.japanese.replaceFirst(ex.surface, '＿＿'),
      hint: ex.english,
      correct: ex.surface,
      wrong: wrong,
      item: item,
      takeaway: '${ex.japanese}  ${ex.english}',
    );
  }

  QuizQuestion? _register(StudyItem item) {
    final dict = dictionary;
    if (dict == null) return null;
    final entryId = dict.entryIdFor(item.headword, item.reading);
    final entry = entryId == null ? null : dict.entry(entryId);
    if (entry == null) return null;

    final alts = dict.alternativesFor(entry).where((a) => a.headword != entry.headword).toList();
    // The right answer must be a common word: learning that 夫子 is an
    // honorific "teacher" is trivia, not Japanese you'll use.
    final marked = alts.where((a) => a.common && _phrases.containsKey(a.register)).toList();
    if (marked.isEmpty) return null;
    final target = marked[_random.nextInt(marked.length)];
    final register = target.register;

    // Wrong answers: words of any *other* register, including this word itself
    // if it's not of that register. Common words first, so the wrong answers
    // are words worth knowing too.
    final ownRegister = Register.classify(entry.senses.isEmpty ? const [] : entry.senses.first.misc);
    final others = <_Candidate>[
      if (ownRegister != register) (entry.headword, _registerNote(ownRegister)),
      for (final a in (alts..shuffle(_random))..sort((x, y) => (x.common ? 0 : 1) - (y.common ? 0 : 1)))
        if (a.register != register && a.headword != target.headword) (a.headword, _registerNote(a.register)),
    ];
    final wrong = _distractors(target.headword, others);
    if (wrong == null) return null;
    return _question(
      kind: QuestionKind.register,
      instruction: 'Formal or casual?',
      prompt: 'Which is the ${_phrases[register]} way to say "${target.sharedGloss}"?',
      hint: 'Like ${entry.headword}, but ${_phrases[register]}.',
      correct: target.headword,
      correctWhy: _registerNote(register),
      wrong: wrong,
      item: null,
      takeaway: '${target.headword} (${target.reading}): ${register.label.toLowerCase()} for "${target.sharedGloss}"',
    );
  }

  static String _registerNote(Register r) => r == Register.neutral ? 'Everyday word' : r.label;

  static const _phrases = {
    Register.polite: 'polite',
    Register.honorific: 'honorific (respectful)',
    Register.humble: 'humble',
    Register.formal: 'formal or written',
    Register.casual: 'casual',
    Register.slang: 'slang',
  };

  // -------------------------------------------------------------- helpers

  QuizQuestion _question({
    required QuestionKind kind,
    required String instruction,
    required String prompt,
    String? hint,
    required String correct,
    String? correctWhy,
    required List<_Candidate> wrong,
    required StudyItem? item,
    required String takeaway,
  }) {
    final all = <_Candidate>[(correct, correctWhy), ...wrong]..shuffle(_random);
    return QuizQuestion(
      kind: kind,
      instruction: instruction,
      prompt: prompt,
      hint: hint,
      options: [for (final o in all) o.$1],
      answer: all.indexWhere((o) => o.$1 == correct),
      explanations: [for (final o in all) o.$2],
      item: item,
      takeaway: takeaway,
    );
  }

  /// Three distinct wrong answers from [candidates] (none equal to [correct]),
  /// or null if there aren't three.
  List<_Candidate>? _distractors(String correct, Iterable<_Candidate> candidates) {
    final seen = <String>{_norm(correct)};
    final out = <_Candidate>[];
    for (final c in candidates) {
      if (seen.add(_norm(c.$1))) out.add(c);
      if (out.length == 3) return out;
    }
    return null;
  }

  static String _norm(String s) => s.trim().toLowerCase();
}

/// "食べる (たべる): to eat" (no reading for kanji or kana-only words).
String takeawayFor(StudyItem item) {
  final reading = item.kind == ContentKind.kanji || item.reading == item.headword ? '' : ' (${item.reading})';
  return '${item.headword}$reading: ${shortMeaning(item)}';
}

/// A short meaning for an option: kanji meanings are long comma lists
/// ("bad, vice, rascal, ..."), so keep the first two.
String shortMeaning(StudyItem item) {
  if (item.kind != ContentKind.kanji) return item.meaning;
  return _firstTwo(item.meaning);
}

String _firstTwo(String commaList) =>
    commaList.split(',').map((m) => m.trim()).where((m) => m.isNotEmpty).take(2).join(', ');

/// Where wrong answers come from: your other cards first (more useful to tell
/// apart), then common words from the bundled deck so a small collection
/// still gets four options. Each comes with what it actually is.
class _Pools {
  final List<StudyItem> met;
  final List<VocabData> vocab;
  final List<KanjiData> kanji;

  _Pools(this.met, this.vocab, this.kanji);

  static Future<_Pools> load(ContentDatabase content, List<StudyItem> met, Random random) async {
    final vocab = await (content.select(content.vocab)
          ..orderBy([(t) => OrderingTerm(expression: t.frequencyRank, nulls: NullsOrder.last)])
          ..limit(400))
        .get();
    final kanji = await content.select(content.kanji).get();
    return _Pools([...met]..shuffle(random), vocab..shuffle(random), kanji..shuffle(random));
  }

  Iterable<StudyItem> _met(bool kanji) => met.where((m) => (m.kind == ContentKind.kanji) == kanji);

  static String _word(String headword, String reading) => headword == reading ? headword : '$headword ($reading)';

  Iterable<_Candidate> meanings(bool kanji) => kanji
      ? [
          for (final m in _met(true)) (shortMeaning(m), "That's ${m.headword}"),
          for (final k in this.kanji) (_firstTwo(k.meanings), "That's ${k.character}"),
        ]
      : [
          for (final m in _met(false)) (m.meaning, "That's ${_word(m.headword, m.reading)}"),
          for (final v in vocab) (v.meaning, "That's ${_word(v.kanjiForm ?? v.reading, v.reading)}"),
        ];

  Iterable<_Candidate> headwords(bool kanji) => kanji
      ? [
          for (final m in _met(true)) (m.headword, 'Means "${shortMeaning(m)}"'),
          for (final k in this.kanji) (k.character, 'Means "${_firstTwo(k.meanings)}"'),
        ]
      : [
          for (final m in _met(false)) (m.headword, '${_word(m.headword, m.reading)}: ${m.meaning}'),
          for (final v in vocab) (v.kanjiForm ?? v.reading, '${_word(v.kanjiForm ?? v.reading, v.reading)}: ${v.meaning}'),
        ];

  Iterable<_Candidate> get readings => [
        for (final m in _met(false)) (m.reading, "That's how ${m.headword} is read (${m.meaning})"),
        for (final v in vocab) (v.reading, "That's how ${v.kanjiForm ?? v.reading} is read (${v.meaning})"),
      ];
}

const _voicing = {
  'か': 'が', 'き': 'ぎ', 'く': 'ぐ', 'け': 'げ', 'こ': 'ご',
  'さ': 'ざ', 'し': 'じ', 'す': 'ず', 'せ': 'ぜ', 'そ': 'ぞ',
  'た': 'だ', 'ち': 'ぢ', 'つ': 'づ', 'て': 'で', 'と': 'ど',
  'は': 'ば', 'ひ': 'び', 'ふ': 'ぶ', 'へ': 'べ', 'ほ': 'ぼ',
};
const _small = {'ゃ': 'や', 'ゅ': 'ゆ', 'ょ': 'よ'};
const _oRow = 'こそとのほもよろごぞどぼぽょ';

/// Readings that look like [reading] but are wrong, the mistakes learners
/// actually make, each with what's wrong with it: a missing or extra small っ
/// (がっこう / がこう), a missing or extra long vowel (こうこう / ここう), a
/// voiced or unvoiced sound (か / が), a big ゆ for a small ゅ. Never includes
/// [reading] itself.
Map<String, String> readingLookalikes(String reading) {
  final r = reading.split('');
  final out = <String, String>{};
  void add(List<String> parts, String why) => out.putIfAbsent(parts.join(), () => why);

  for (var i = 0; i < r.length; i++) {
    final c = r[i];
    // っ: drop it, or double a consonant that doesn't have one.
    if (c == 'っ') {
      add([...r.sublist(0, i), ...r.sublist(i + 1)], 'Missing the small っ (the held sound)');
    }
    if (i > 0 && r[i - 1] != 'っ' && r[i - 1] != 'ん' && (_voicing.containsKey(c) || _voicing.containsValue(c) || 'ぱぴぷぺぽ'.contains(c))) {
      add([...r.sublist(0, i), 'っ', ...r.sublist(i)], 'There is no small っ (held sound) in this word');
    }
    // Long vowels: drop an う after an o-row sound, or add one.
    if (c == 'う' && i > 0 && _oRow.contains(r[i - 1])) {
      add([...r.sublist(0, i), ...r.sublist(i + 1)], 'Missing the long vowel (${r[i - 1]}う)');
    }
    if (_oRow.contains(c) && (i + 1 >= r.length || r[i + 1] != 'う')) {
      add([...r.sublist(0, i + 1), 'う', ...r.sublist(i + 1)], 'The vowel in $c is short here, not $cう');
    }
    // Voicing.
    final voiced = _voicing[c];
    if (voiced != null) add([...r.sublist(0, i), voiced, ...r.sublist(i + 1)], 'It is $c here, not $voiced');
    final unvoiced = _voicing.entries.where((e) => e.value == c).map((e) => e.key).firstOrNull;
    if (unvoiced != null) add([...r.sublist(0, i), unvoiced, ...r.sublist(i + 1)], 'It is $c here, not $unvoiced');
    // Small ゃゅょ read as big ones.
    final big = _small[c];
    if (big != null && i > 0) {
      add([...r.sublist(0, i), big, ...r.sublist(i + 1)], 'Small $c (${r[i - 1]}$c is one sound), not a big $big');
    }
  }
  out.remove(reading);
  return out;
}
