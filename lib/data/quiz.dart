import 'dart:math';

import 'package:drift/drift.dart' show OrderingTerm, NullsOrder;

import 'content_database.dart';
import 'dictionary_database.dart';
import 'dictionary_models.dart';
import 'study_session.dart';

/// The quiz: short multiple-choice rounds over words you've already met in
/// reviews. It's practice, not a review: answers aren't logged and don't touch
/// the streak. The one link to scheduling is that a miss pulls that card
/// forward so it's due now ([StudySession.pullForward]); right answers change
/// nothing.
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

  /// Shown next to each option once answered (the register of each word in a
  /// register question), or null for none.
  final List<String?> optionNotes;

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
    required this.optionNotes,
    required this.item,
    required this.takeaway,
  });

  String get correctOption => options[answer];
}

/// Builds rounds. [dictionary] is optional: without it there are no sentence
/// or register questions, but the rest still works.
class QuizBuilder {
  final StudySession session;
  final ContentDatabase content;
  final DictionaryDatabase? dictionary;
  final Random _random;

  static const roundSize = 10;

  /// At most this many register questions per round: they're about words you
  /// haven't studied, so they shouldn't crowd out the ones you have.
  static const maxRegisterQuestions = 2;

  QuizBuilder({required this.session, required this.content, this.dictionary, Random? random})
      : _random = random ?? Random();

  /// A round of up to [size] questions; empty if you haven't met any words
  /// yet. Weaker cards (lower stability) are more likely to come up.
  Future<List<QuizQuestion>> buildRound({int size = roundSize}) async {
    final met = await session.metItems();
    if (met.isEmpty) return const [];
    final pools = await _Pools.load(content, met, _random);

    final questions = <QuizQuestion>[];
    final used = <String>{}; // "contentType:id:kind", so nothing repeats exactly
    var registers = 0;

    for (final item in _pick(met, size)) {
      final kinds = _kindsFor(item)..shuffle(_random);
      for (final kind in kinds) {
        final key = '${item.contentTypeLabel}:${item.contentId}:${kind.name}';
        if (used.contains(key)) continue;
        if (kind == QuestionKind.register && registers >= maxRegisterQuestions) continue;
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

  /// [size] items, weaker cards first-ish. With fewer cards than that, cards
  /// repeat (with a different question each time).
  List<StudyItem> _pick(List<StudyItem> met, int size) {
    final weighted = [
      for (final m in met) (m, (m.state.stability + 0.5) * (0.5 + _random.nextDouble())),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final ordered = [for (final w in weighted) w.$1];
    return [for (var i = 0; i < size * 2; i++) ordered[i % ordered.length]];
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
    final correct = _shortMeaning(item);
    final wrong = _distractors(correct, pools.meanings(item.kind == ContentKind.kanji));
    if (wrong == null) return null;
    final (options, answer) = _shuffleIn(correct, wrong);
    return QuizQuestion(
      kind: QuestionKind.meaning,
      instruction: 'What does this mean?',
      prompt: item.headword,
      hint: item.kind != ContentKind.kanji && item.reading != item.headword ? item.reading : null,
      options: options,
      answer: answer,
      optionNotes: List.filled(options.length, null),
      item: item,
      takeaway: _takeaway(item),
    );
  }

  QuizQuestion? _word(StudyItem item, _Pools pools) {
    final wrong = _distractors(item.headword, pools.headwords(item.kind == ContentKind.kanji));
    if (wrong == null) return null;
    final (options, answer) = _shuffleIn(item.headword, wrong);
    return QuizQuestion(
      kind: QuestionKind.word,
      instruction: 'Which one means this?',
      prompt: _shortMeaning(item),
      options: options,
      answer: answer,
      optionNotes: List.filled(options.length, null),
      item: item,
      takeaway: _takeaway(item),
    );
  }

  QuizQuestion? _reading(StudyItem item, _Pools pools) {
    final lookalikes = readingLookalikes(item.reading).toList()..shuffle(_random);
    final similar = pools.readings
        .where((r) => (r.length - item.reading.length).abs() <= 1)
        .toList()
      ..shuffle(_random);
    // Mostly near-misses (the point of the question), topped up with real
    // readings of other words.
    final wrong = _distractors(item.reading, [...lookalikes.take(2), ...similar, ...lookalikes.skip(2)]);
    if (wrong == null) return null;
    final (options, answer) = _shuffleIn(item.reading, wrong);
    return QuizQuestion(
      kind: QuestionKind.reading,
      instruction: 'How is this read?',
      prompt: item.headword,
      options: options,
      answer: answer,
      optionNotes: List.filled(options.length, null),
      item: item,
      takeaway: _takeaway(item),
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
    final correct = ex.surface;
    final pool = byReading ? pools.readings : pools.headwords(false);
    final wrong = _distractors(correct, pool.where((w) => !ex.japanese.contains(w)));
    if (wrong == null) return null;
    final (options, answer) = _shuffleIn(correct, wrong);
    return QuizQuestion(
      kind: QuestionKind.sentence,
      instruction: 'Which word fills the gap?',
      prompt: ex.japanese.replaceFirst(ex.surface, '＿＿'),
      hint: ex.english,
      options: options,
      answer: answer,
      optionNotes: List.filled(options.length, null),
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
    // if it's not of that register.
    final ownRegister = Register.classify(entry.senses.isEmpty ? const [] : entry.senses.first.misc);
    final others = <(String, Register)>[
      if (ownRegister != register) (entry.headword, ownRegister),
      // Common words first, so the wrong answers are words worth knowing too.
      for (final a in (alts..shuffle(_random))..sort((x, y) => (x.common ? 0 : 1) - (y.common ? 0 : 1)))
        if (a.register != register && a.headword != target.headword) (a.headword, a.register),
    ];
    final seen = <String>{target.headword};
    final wrong = <(String, Register)>[];
    for (final o in others) {
      if (seen.add(o.$1)) wrong.add(o);
      if (wrong.length == 3) break;
    }
    if (wrong.length < 3) return null;

    final all = [(target.headword, register), ...wrong]..shuffle(_random);
    return QuizQuestion(
      kind: QuestionKind.register,
      instruction: 'Formal or casual?',
      prompt: 'Which is the ${_phrases[register]} way to say "${target.sharedGloss}"?',
      hint: 'Like ${entry.headword}, but ${_phrases[register]}.',
      options: [for (final a in all) a.$1],
      answer: all.indexWhere((a) => a.$1 == target.headword),
      optionNotes: [for (final a in all) a.$2.label],
      item: null,
      takeaway: '${target.headword} (${target.reading}): ${register.label.toLowerCase()} for "${target.sharedGloss}"',
    );
  }

  static const _phrases = {
    Register.polite: 'polite',
    Register.honorific: 'honorific (respectful)',
    Register.humble: 'humble',
    Register.formal: 'formal or written',
    Register.casual: 'casual',
    Register.slang: 'slang',
  };

  // -------------------------------------------------------------- helpers

  /// Three distinct wrong answers from [candidates] (none equal to [correct]),
  /// or null if there aren't three.
  List<String>? _distractors(String correct, Iterable<String> candidates) {
    final key = _norm(correct);
    final seen = <String>{key};
    final out = <String>[];
    for (final c in candidates) {
      if (seen.add(_norm(c))) out.add(c);
      if (out.length == 3) return out;
    }
    return null;
  }

  (List<String>, int) _shuffleIn(String correct, List<String> wrong) {
    final options = [correct, ...wrong]..shuffle(_random);
    return (options, options.indexOf(correct));
  }

  static String _norm(String s) => s.trim().toLowerCase();

  static String _takeaway(StudyItem item) {
    final reading = item.kind == ContentKind.kanji || item.reading == item.headword ? '' : ' (${item.reading})';
    return '${item.headword}$reading: ${_shortMeaning(item)}';
  }
}

/// A short meaning for an option: kanji meanings are long comma lists
/// ("bad, vice, rascal, ..."), so keep the first two.
String _shortMeaning(StudyItem item) {
  if (item.kind != ContentKind.kanji) return item.meaning;
  return item.meaning.split(',').map((m) => m.trim()).where((m) => m.isNotEmpty).take(2).join(', ');
}

/// Where wrong answers come from: your other cards first (more useful to tell
/// apart), then common words from the bundled deck so a small collection
/// still gets four options.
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

  Iterable<String> meanings(bool kanji) => kanji
      ? [..._met(true).map(_shortMeaning), ...this.kanji.map((k) => k.meanings.split(',').take(2).map((m) => m.trim()).join(', '))]
      : [..._met(false).map((m) => m.meaning), ...vocab.map((v) => v.meaning)];

  Iterable<String> headwords(bool kanji) => kanji
      ? [..._met(true).map((m) => m.headword), ...this.kanji.map((k) => k.character)]
      : [..._met(false).map((m) => m.headword), ...vocab.map((v) => v.kanjiForm ?? v.reading)];

  Iterable<String> get readings => [..._met(false).map((m) => m.reading), ...vocab.map((v) => v.reading)];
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
/// actually make: a missing or extra small っ (がっこう / がこう), a missing
/// or extra long vowel (こうこう / ここう), a voiced or unvoiced sound
/// (か / が), a big ゆ for a small ゅ. Never includes [reading] itself.
Set<String> readingLookalikes(String reading) {
  final r = reading.split('');
  final out = <String>{};
  String join(List<String> parts) => parts.join();

  for (var i = 0; i < r.length; i++) {
    final c = r[i];
    // っ: drop it, or double a consonant that doesn't have one.
    if (c == 'っ') out.add(join([...r.sublist(0, i), ...r.sublist(i + 1)]));
    if (i > 0 && r[i - 1] != 'っ' && r[i - 1] != 'ん' && (_voicing.containsKey(c) || _voicing.containsValue(c) || 'ぱぴぷぺぽ'.contains(c))) {
      out.add(join([...r.sublist(0, i), 'っ', ...r.sublist(i)]));
    }
    // Long vowels: drop an う after an o-row sound, or add one.
    if (c == 'う' && i > 0 && _oRow.contains(r[i - 1])) out.add(join([...r.sublist(0, i), ...r.sublist(i + 1)]));
    if (_oRow.contains(c) && (i + 1 >= r.length || r[i + 1] != 'う')) {
      out.add(join([...r.sublist(0, i + 1), 'う', ...r.sublist(i + 1)]));
    }
    // Voicing.
    final voiced = _voicing[c];
    if (voiced != null) out.add(join([...r.sublist(0, i), voiced, ...r.sublist(i + 1)]));
    final unvoiced = _voicing.entries.where((e) => e.value == c).map((e) => e.key).firstOrNull;
    if (unvoiced != null) out.add(join([...r.sublist(0, i), unvoiced, ...r.sublist(i + 1)]));
    // Small ゃゅょ read as big ones.
    final big = _small[c];
    if (big != null) out.add(join([...r.sublist(0, i), big, ...r.sublist(i + 1)]));
  }
  out.remove(reading);
  return out;
}
