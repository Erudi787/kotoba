import '../core/fsrs.dart';
import 'app_database.dart';

/// Numbers for the Stats page, all worked out from your own review data.
class StudyStats {
  /// Cards you've started: words (bundled + added) and standalone kanji.
  final int words;
  final int kanji;

  /// Cards FSRS expects you to keep for three weeks or more (stability >= 21
  /// days): "well known".
  final int wellKnown;

  final int totalReviews;
  final int daysStudied;

  /// Of your reviews in the last 30 days (not counting a card's very first
  /// one), the share you remembered (anything but "Missed"). Null with none.
  final double? retention30;

  /// FSRS's estimate of how much of your deck you'd recall right now: the
  /// mean retrievability over your cards. Null with no cards.
  final double? memoryNow;

  /// Reviews per day for the last [historyDays] days, oldest first, today last.
  final List<int> reviewsPerDay;

  /// Cards due per day for the next [forecastDays] days, today first (today
  /// includes anything overdue).
  final List<int> forecast;

  const StudyStats({
    required this.words,
    required this.kanji,
    required this.wellKnown,
    required this.totalReviews,
    required this.daysStudied,
    required this.retention30,
    required this.memoryNow,
    required this.reviewsPerDay,
    required this.forecast,
  });

  bool get empty => words + kanji == 0;

  static const historyDays = 14;
  static const forecastDays = 7;

  /// Stability, in days, from which a card counts as well known.
  static const wellKnownDays = 21.0;
}

Future<StudyStats> computeStats(AppDatabase app, {DateTime? now}) async {
  final t = now ?? DateTime.now();
  final today = DateTime(t.year, t.month, t.day);
  final cards = await app.select(app.reviewCards).get();
  final logs = await app.select(app.reviewLogs).get();
  final fsrs = Fsrs();

  // Retention: skip each card's first-ever review (that's learning, not recall).
  // (Earliest by time, not by row id: a restored backup needn't keep order.)
  final firstLog = <int, ReviewLog>{};
  for (final l in logs) {
    final prev = firstLog[l.cardId];
    if (prev == null || l.reviewedAt.isBefore(prev.reviewedAt) || (l.reviewedAt == prev.reviewedAt && l.id < prev.id)) {
      firstLog[l.cardId] = l;
    }
  }
  final since = t.subtract(const Duration(days: 30));
  final recent = logs.where((l) => !l.reviewedAt.isBefore(since) && firstLog[l.cardId]?.id != l.id).toList();
  final remembered = recent.where((l) => l.rating > Rating.again.index + 1).length;

  DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);
  // Rounded, not truncated: a day can be 23 or 25 hours long around DST.
  int daysFromToday(DateTime d) => (dayOf(d).difference(today).inHours / 24).round();

  final perDay = List<int>.filled(StudyStats.historyDays, 0);
  for (final l in logs) {
    final ago = -daysFromToday(l.reviewedAt);
    if (ago >= 0 && ago < StudyStats.historyDays) perDay[StudyStats.historyDays - 1 - ago]++;
  }

  final forecast = List<int>.filled(StudyStats.forecastDays, 0);
  for (final c in cards) {
    final ahead = daysFromToday(c.due);
    final slot = ahead < 0 ? 0 : ahead;
    if (slot < StudyStats.forecastDays) forecast[slot]++;
  }

  final memory = [
    for (final c in cards)
      fsrs.retrievability(
        CardState(
          stability: c.stability,
          difficulty: c.difficulty,
          due: c.due,
          lastReviewedAt: c.lastReviewedAt,
          reps: c.reps,
          lapses: c.lapses,
        ),
        now: t,
      ),
  ];

  return StudyStats(
    words: cards.where((c) => c.contentType != 'kanji').length,
    kanji: cards.where((c) => c.contentType == 'kanji').length,
    wellKnown: cards.where((c) => c.stability >= StudyStats.wellKnownDays).length,
    totalReviews: logs.length,
    daysStudied: {for (final l in logs) dayOf(l.reviewedAt)}.length,
    retention30: recent.isEmpty ? null : remembered / recent.length,
    memoryNow: memory.isEmpty ? null : memory.reduce((a, b) => a + b) / memory.length,
    reviewsPerDay: perDay,
    forecast: forecast,
  );
}
