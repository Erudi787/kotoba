import 'dart:math' as math;

/// FSRS (Free Spaced Repetition Scheduler) implementation, "Review state"
/// formulas only — no separate Learning/Relearning state machine with
/// sub-day scheduling, since sessions are capped at 15 cards / 5 min and
/// re-seeing a card minutes later doesn't fit that. Every rating (including
/// the first) schedules a day-granularity interval via the same formulas
/// real FSRS uses once a card reaches its Review state.
///
/// Formulas and default weights verified against py-fsrs 3.1.0
/// (github.com/open-spaced-repetition/py-fsrs), the reference
/// implementation for FSRS-4.5. Cross-checked numerically in
/// test/fsrs_test.dart against values generated from that library —
/// see tool/seed_db-adjacent script notes there for how to regenerate.
enum Rating { again, hard, good, easy }

class CardState {
  final double stability;
  final double difficulty;
  final DateTime due;
  final DateTime? lastReviewedAt;
  final int reps;
  final int lapses;

  const CardState({
    required this.stability,
    required this.difficulty,
    required this.due,
    required this.lastReviewedAt,
    required this.reps,
    required this.lapses,
  });

  factory CardState.fresh() => CardState(
        stability: 0,
        difficulty: 0,
        due: DateTime.now(),
        lastReviewedAt: null,
        reps: 0,
        lapses: 0,
      );
}

class Fsrs {
  // FSRS-4.5 default parameter set (w0..w16).
  static const List<double> _w = [
    0.4072, 1.1829, 3.1262, 15.4722, 7.2102, 0.5316, 1.0651, 0.0234,
    1.616, 0.1544, 1.0824, 1.9813, 0.0953, 0.2975, 2.2042, 0.2407, 2.9466,
  ];

  static const double _decay = -0.5;
  // 0.9 ** (1 / decay) - 1, i.e. 19/81.
  static final double _factor = math.pow(0.9, 1 / _decay) - 1;

  static const double _requestRetention = 0.9;
  static const int _maximumIntervalDays = 36500;

  /// FSRS's estimate of the chance you'd recall [card] at [now] (0..1), from
  /// the same forgetting curve scheduling uses. 0 for a card never reviewed.
  double retrievability(CardState card, {required DateTime now}) {
    final last = card.lastReviewedAt;
    if (last == null || card.stability <= 0) return 0;
    final days = now.difference(last).inSeconds / Duration.secondsPerDay;
    if (days <= 0) return 1;
    return math.pow(1 + _factor * days / card.stability, _decay).toDouble();
  }

  CardState review(CardState card, Rating rating, {DateTime? now}) {
    final reviewedAt = now ?? DateTime.now();
    final elapsedDays = card.lastReviewedAt == null
        ? 0
        : reviewedAt.difference(card.lastReviewedAt!).inDays;
    final r = rating.index + 1; // FSRS rating scale: 1=again..4=easy.
    final isNew = card.reps == 0;

    final newDifficulty =
        isNew ? _initDifficulty(r) : _nextDifficulty(card.difficulty, r);

    final double newStability;
    if (isNew) {
      newStability = _initStability(r);
    } else {
      final retrievability = _forgettingCurve(elapsedDays, card.stability);
      newStability = rating == Rating.again
          ? _nextForgetStability(card.difficulty, card.stability, retrievability)
          : _nextRecallStability(card.difficulty, card.stability, retrievability, r);
    }

    final intervalDays = _nextIntervalDays(newStability);

    return CardState(
      stability: newStability,
      difficulty: newDifficulty,
      due: reviewedAt.add(Duration(days: intervalDays)),
      lastReviewedAt: reviewedAt,
      reps: card.reps + 1,
      lapses: rating == Rating.again ? card.lapses + 1 : card.lapses,
    );
  }

  double _initStability(int r) => math.max(_w[r - 1], 0.1);

  double _initDifficulty(int r) =>
      (_w[4] - math.exp(_w[5] * (r - 1)) + 1).clamp(1, 10);

  double _nextDifficulty(double d, int r) {
    final next = d - _w[6] * (r - 3);
    return _meanReversion(_initDifficulty(4), next).clamp(1, 10);
  }

  double _meanReversion(double init, double current) =>
      _w[7] * init + (1 - _w[7]) * current;

  double _nextRecallStability(double d, double s, double retrievability, int r) {
    final hardPenalty = r == 2 ? _w[15] : 1.0;
    final easyBonus = r == 4 ? _w[16] : 1.0;
    return s *
        (1 +
            math.exp(_w[8]) *
                (11 - d) *
                math.pow(s, -_w[9]) *
                (math.exp((1 - retrievability) * _w[10]) - 1) *
                hardPenalty *
                easyBonus);
  }

  double _nextForgetStability(double d, double s, double retrievability) {
    return _w[11] *
        math.pow(d, -_w[12]) *
        (math.pow(s + 1, _w[13]) - 1) *
        math.exp((1 - retrievability) * _w[14]);
  }

  double _forgettingCurve(int elapsedDays, double stability) {
    return math.pow(1 + _factor * elapsedDays / stability, _decay).toDouble();
  }

  int _nextIntervalDays(double stability) {
    final interval =
        stability / _factor * (math.pow(_requestRetention, 1 / _decay) - 1);
    return interval.round().clamp(1, _maximumIntervalDays);
  }
}
