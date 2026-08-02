import 'package:flutter_test/flutter_test.dart';
import 'package:kotoba/core/fsrs.dart';

/// Reference values generated from py-fsrs 3.1.0
/// (github.com/open-spaced-repetition/py-fsrs), calling its raw formula
/// methods (init_stability, init_difficulty, next_difficulty,
/// forgetting_curve, next_recall_stability, next_forget_stability,
/// next_interval) directly rather than its New/Learning state machine —
/// that's the subset [Fsrs.review] implements. Regenerate with:
///
///   pip install fsrs==3.1.0
///   (see the python snippet in the PR/commit that added this file)
void main() {
  final fsrs = Fsrs();

  /// Steps through [ratings], feeding `elapsedDays[i]` as the number of
  /// days since the previous review (0 for the first review), and returns
  /// the resulting [CardState] after each step.
  List<CardState> runSequence(List<Rating> ratings, List<int> elapsedDays) {
    var card = CardState.fresh();
    final states = <CardState>[];
    var t = DateTime.utc(2026, 1, 1);
    for (var i = 0; i < ratings.length; i++) {
      t = t.add(Duration(days: elapsedDays[i]));
      card = fsrs.review(card, ratings[i], now: t);
      states.add(card);
    }
    return states;
  }

  int intervalDaysOf(CardState card) =>
      card.due.difference(card.lastReviewedAt!).inDays;

  group('single first review (per-rating init formulas)', () {
    final expected = {
      Rating.again: (stability: 0.4072, difficulty: 7.2102, interval: 1),
      Rating.hard: (stability: 1.1829, difficulty: 6.508547223894037, interval: 1),
      Rating.good: (stability: 3.1262, difficulty: 5.314577829570867, interval: 3),
      Rating.easy: (stability: 15.4722, difficulty: 3.28285649513529, interval: 15),
    };

    expected.forEach((rating, exp) {
      test('$rating', () {
        final states = runSequence([rating], [0]);
        final card = states.single;
        expect(card.stability, closeTo(exp.stability, 1e-6));
        expect(card.difficulty, closeTo(exp.difficulty, 1e-6));
        expect(intervalDaysOf(card), exp.interval);
        expect(card.reps, 1);
        expect(card.lapses, rating == Rating.again ? 1 : 0);
      });
    });
  });

  test('sequence: good, good, good, hard, again, good', () {
    // Each review happens exactly on the previous step's due date.
    final states = runSequence(
      [Rating.good, Rating.good, Rating.good, Rating.hard, Rating.again, Rating.good],
      [0, 3, 11, 36, 53, 5],
    );

    final expected = [
      (stability: 3.1262, difficulty: 5.314577829570867, interval: 3, lapses: 0),
      (stability: 11.388439207533414, difficulty: 5.267035550345074, interval: 11, lapses: 0),
      (stability: 36.39366645597799, difficulty: 5.220605760453165, interval: 36, lapses: 0),
      (stability: 52.95221969636799, difficulty: 6.215439087644727, interval: 53, lapses: 0),
      (stability: 4.72284065320542, difficulty: 8.227169974980006, interval: 5, lapses: 1),
      (stability: 10.96355566056056, difficulty: 8.11147303955164, interval: 11, lapses: 1),
    ];

    for (var i = 0; i < expected.length; i++) {
      final exp = expected[i];
      final card = states[i];
      expect(card.stability, closeTo(exp.stability, 1e-6), reason: 'step $i stability');
      expect(card.difficulty, closeTo(exp.difficulty, 1e-6), reason: 'step $i difficulty');
      expect(card.due.difference(card.lastReviewedAt!).inDays, exp.interval, reason: 'step $i interval');
      expect(card.lapses, exp.lapses, reason: 'step $i lapses');
      expect(card.reps, i + 1, reason: 'step $i reps');
    }
  });

  test('sequence: again, again (1 day later), good (1 day later)', () {
    final states = runSequence(
      [Rating.again, Rating.again, Rating.good],
      [0, 1, 1],
    );

    final expected = [
      (stability: 0.4072, difficulty: 7.2102, interval: 1, lapses: 1),
      (stability: 0.27491830347692675, difficulty: 9.198653481986167, interval: 1, lapses: 2),
      (stability: 1.2874699000922938, difficulty: 9.060223832493856, interval: 1, lapses: 2),
    ];

    for (var i = 0; i < expected.length; i++) {
      final exp = expected[i];
      final card = states[i];
      expect(card.stability, closeTo(exp.stability, 1e-6), reason: 'step $i stability');
      expect(card.difficulty, closeTo(exp.difficulty, 1e-6), reason: 'step $i difficulty');
      expect(card.due.difference(card.lastReviewedAt!).inDays, exp.interval, reason: 'step $i interval');
      expect(card.lapses, exp.lapses, reason: 'step $i lapses');
    }
  });

  group('invariants', () {
    test('difficulty always clamped to [1, 10]', () {
      var card = CardState.fresh();
      var t = DateTime.utc(2026, 1, 1);
      // Hammer "again" repeatedly, which pushes difficulty up.
      for (var i = 0; i < 50; i++) {
        card = fsrs.review(card, Rating.again, now: t);
        expect(card.difficulty, inInclusiveRange(1, 10));
        t = t.add(const Duration(days: 1));
      }
    });

    test('due date is always strictly after the review time', () {
      var card = CardState.fresh();
      card = fsrs.review(card, Rating.again, now: DateTime.utc(2026, 1, 1));
      expect(card.due.isAfter(card.lastReviewedAt!), isTrue);
    });

    test('easy rating yields a longer interval than good from a fresh card', () {
      final good = fsrs.review(CardState.fresh(), Rating.good, now: DateTime.utc(2026, 1, 1));
      final easy = fsrs.review(CardState.fresh(), Rating.easy, now: DateTime.utc(2026, 1, 1));
      expect(easy.stability, greaterThan(good.stability));
      expect(
        easy.due.difference(easy.lastReviewedAt!),
        greaterThan(good.due.difference(good.lastReviewedAt!)),
      );
    });

    test('again rating resets stability lower than a hard/good/easy rating would', () {
      final again = fsrs.review(CardState.fresh(), Rating.again, now: DateTime.utc(2026, 1, 1));
      final hard = fsrs.review(CardState.fresh(), Rating.hard, now: DateTime.utc(2026, 1, 1));
      expect(again.stability, lessThan(hard.stability));
    });

    test('lapses only increments on "again"', () {
      var card = CardState.fresh();
      var t = DateTime.utc(2026, 1, 1);
      card = fsrs.review(card, Rating.good, now: t);
      expect(card.lapses, 0);
      t = t.add(const Duration(days: 3));
      card = fsrs.review(card, Rating.again, now: t);
      expect(card.lapses, 1);
      t = t.add(const Duration(days: 1));
      card = fsrs.review(card, Rating.easy, now: t);
      expect(card.lapses, 1);
    });
  });
}
