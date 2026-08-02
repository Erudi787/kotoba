import 'dart:math' as math;

/// Minimal FSRS (Free Spaced Repetition Scheduler) implementation.
/// Ported from the reference algorithm — see https://github.com/open-spaced-repetition/fsrs4anki
/// Default weights below are FSRS-4.5's published defaults; safe starting
/// point until we have enough review logs to optimize per-user.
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

  static const double _requestRetention = 0.9;

  CardState review(CardState card, Rating rating, {DateTime? now}) {
    final reviewedAt = now ?? DateTime.now();
    final elapsedDays = card.lastReviewedAt == null
        ? 0
        : reviewedAt.difference(card.lastReviewedAt!).inDays;

    final newDifficulty = _nextDifficulty(card.difficulty, rating, isNew: card.reps == 0);
    final newStability = card.reps == 0
        ? _initialStability(rating)
        : _nextStability(card.stability, newDifficulty, rating, elapsedDays);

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

  double _initialStability(Rating rating) => _w[rating.index];

  double _nextDifficulty(double d, Rating rating, {required bool isNew}) {
    if (isNew) return _w[4] - (rating.index - 2) * _w[5];
    final delta = -_w[6] * (rating.index - 2);
    final next = d + delta * ((10 - d) / 9);
    return next.clamp(1, 10);
  }

  double _nextStability(double s, double d, Rating rating, int elapsedDays) {
    if (rating == Rating.again) {
      return _w[11] *
          math.pow(d, -_w[12]) *
          (math.pow(s + 1, _w[13]) - 1) *
          math.exp(_w[14]);
    }
    final recall = _forgettingCurve(elapsedDays, s);
    final factor = rating == Rating.hard
        ? _w[15]
        : rating == Rating.easy
            ? _w[16]
            : 1.0;
    return s *
        (1 +
            math.exp(_w[8]) *
                (11 - d) *
                math.pow(s, -_w[9]) *
                (math.exp((1 - recall) * _w[10]) - 1) *
                factor);
  }

  double _forgettingCurve(int elapsedDays, double stability) {
    return math.pow(1 + elapsedDays / (9 * stability), -1).toDouble();
  }

  int _nextIntervalDays(double stability) {
    final interval = stability * 9 * (1 / _requestRetention - 1);
    return interval.round().clamp(1, 36500);
  }
}
