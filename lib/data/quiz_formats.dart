import 'dart:math';

import '../core/kana.dart';
import '../core/romaji_input.dart';
import 'quiz.dart';
import 'study_session.dart';

// The two quiz modes that aren't multiple choice: matching (pair words with
// meanings or readings) and typing (type the reading).

/// One pair on a matching board.
class MatchPair {
  final String left;
  final String right;
  final StudyItem item;

  const MatchPair({required this.left, required this.right, required this.item});

  /// "学校 (がっこう): school", shown when a hint reveals this pair and in
  /// the summary if you mismatched it.
  String get takeaway => takeawayFor(item);
}

/// A board of word/answer pairs. [rightOrder] is the shuffled order the right
/// column is shown in (indexes into [pairs]).
class MatchBoard {
  /// "Match each word to its meaning".
  final String instruction;
  final List<MatchPair> pairs;
  final List<int> rightOrder;

  const MatchBoard({required this.instruction, required this.pairs, required this.rightOrder});
}

class TypingQuestion {
  final StudyItem item;

  /// The reading to type, in hiragana.
  final String answer;

  const TypingQuestion({required this.item, required this.answer});

  String get prompt => item.headword;
  String get meaning => shortMeaning(item);
  String get takeaway => takeawayFor(item);

  /// Whether [typed] (kana, katakana or romaji) is the reading.
  bool accepts(String typed) => normalise(typed) == answer;

  /// What's wrong with a wrong answer, when it's a recognisable slip
  /// ("Missing the small っ"), else null.
  String? whyWrong(String typed) {
    final kana = normalise(typed);
    if (kana == null || kana == answer) return null;
    return readingLookalikes(answer)[kana];
  }

  /// [typed] as hiragana, or null if it isn't kana or romaji.
  static String? normalise(String typed) {
    final t = typed.trim().replaceAll(' ', '');
    if (t.isEmpty) return null;
    final romaji = kanaFromRomaji(t);
    if (romaji != null) return romaji;
    final kana = toHiragana(t);
    return RegExp(r'^[ぁ-ゟー]+$').hasMatch(kana) ? kana : null;
  }
}

/// Builds matching boards and typing rounds from the cards you've met.
class QuizFormats {
  final QuizBuilder builder;
  final Random _random;

  /// Pairs per matching board, and boards per round: 2 x 5 = 10 words.
  static const pairsPerBoard = 5;
  static const boardsPerRound = 2;

  /// A board needs at least this many pairs to be worth playing.
  static const minPairs = 3;

  QuizFormats(this.builder, {Random? random}) : _random = random ?? Random();

  /// Up to [boardsPerRound] boards. The first pairs words with meanings; the
  /// second pairs kanji words with readings when there are enough of them.
  /// Empty if you haven't met at least [minPairs] distinct words.
  Future<List<MatchBoard>> matchingRound() async {
    final met = await builder.session.metItems();
    final unique = _distinct(builder.pick(met, met.length));
    if (unique.length < minPairs) return const [];

    final boards = <MatchBoard>[];
    var rest = unique;
    for (var b = 0; b < boardsPerRound && rest.length >= minPairs; b++) {
      final readable = rest.where((i) => i.kind != ContentKind.kanji && i.headword != i.reading).toList();
      final byReading = b == 1 && readable.length >= pairsPerBoard;
      final pool = byReading ? readable : rest;
      final pairs = <MatchPair>[];
      final lefts = <String>{}, rights = <String>{};
      for (final item in pool) {
        final right = byReading ? item.reading : shortMeaning(item);
        if (!lefts.add(item.headword) || !rights.add(right.toLowerCase())) continue;
        pairs.add(MatchPair(left: item.headword, right: right, item: item));
        if (pairs.length == pairsPerBoard) break;
      }
      if (pairs.length < minPairs) break;
      final order = List.generate(pairs.length, (i) => i)..shuffle(_random);
      boards.add(MatchBoard(
        instruction: byReading ? 'Match each word to its reading' : 'Match each word to its meaning',
        pairs: pairs,
        rightOrder: order,
      ));
      final used = {for (final p in pairs) p.item};
      rest = rest.where((i) => !used.contains(i)).toList();
      // A small collection reuses words on the second board rather than
      // having just one.
      if (rest.length < minPairs) rest = unique;
    }
    return boards;
  }

  /// Up to [size] words to type the reading of: words written with kanji
  /// (kana-only words would show the answer).
  Future<List<TypingQuestion>> typingRound({int size = QuizBuilder.roundSize}) async {
    final met = await builder.session.metItems();
    final typeable = met.where((i) => i.kind != ContentKind.kanji && i.headword != i.reading).toList();
    if (typeable.isEmpty) return const [];
    final picked = _distinct(builder.pick(typeable, typeable.length)).take(size).toList();
    return [for (final i in picked) TypingQuestion(item: i, answer: toHiragana(i.reading))];
  }

  static List<StudyItem> _distinct(List<StudyItem> items) {
    final seen = <String>{};
    return [
      for (final i in items)
        if (seen.add('${i.contentTypeLabel}:${i.contentId}')) i,
    ];
  }
}
