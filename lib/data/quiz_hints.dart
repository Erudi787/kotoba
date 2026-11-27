import 'app_database.dart';

/// How many quiz hints you have and when the next one arrives.
class HintStatus {
  final int available;

  /// When the next hint comes back, or null when you're full.
  final DateTime? nextAt;

  const HintStatus(this.available, this.nextAt);

  bool get full => nextAt == null;
}

/// Quiz hints: you hold at most [max]; a spent hint comes back every
/// [refill] (one at a time, like lives in a game). There's no timer running:
/// the count is worked out from a stored count and the time it was last
/// topped up, so it's right whenever you look, app open or not.
///
/// Stored in the app database's settings table (two keys).
class QuizHints {
  static const max = 3;
  static const refill = Duration(minutes: 15);

  static const _countKey = 'quiz.hints.count';
  static const _anchorKey = 'quiz.hints.anchor';

  final AppDatabase app;

  QuizHints(this.app);

  Future<HintStatus> status({DateTime? now}) async {
    final (count, anchor) = await _read();
    return _settle(count, anchor, now ?? DateTime.now()).$1;
  }

  /// Uses one hint. Returns what's left, or null if there were none.
  Future<HintStatus?> spend({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final (count, anchor) = await _read();
    final (status, settledAnchor) = _settle(count, anchor, t);
    if (status.available == 0) return null;
    // Spending from full starts the refill clock now; otherwise the clock
    // already running keeps going (so spending doesn't delay the next hint).
    final newAnchor = status.full ? t : settledAnchor;
    final left = status.available - 1;
    await _write(left, newAnchor);
    return HintStatus(left, newAnchor.add(refill));
  }

  /// The count after any refills since [anchor], and the anchor to count the
  /// next refill from.
  (HintStatus, DateTime) _settle(int count, DateTime anchor, DateTime now) {
    if (count >= max) return (const HintStatus(max, null), now);
    final elapsed = now.difference(anchor);
    // A clock that went backwards refills nothing (and never takes hints away).
    final gained = elapsed.isNegative ? 0 : elapsed.inMicroseconds ~/ refill.inMicroseconds;
    final available = count + gained >= max ? max : count + gained;
    if (available >= max) return (const HintStatus(max, null), now);
    final next = anchor.add(refill * gained);
    return (HintStatus(available, next.add(refill)), next);
  }

  Future<(int, DateTime)> _read() async {
    final rows = await (app.select(app.settings)..where((s) => s.key.isIn([_countKey, _anchorKey]))).get();
    final values = {for (final r in rows) r.key: r.value};
    final count = int.tryParse(values[_countKey] ?? '') ?? max;
    final anchor = DateTime.tryParse(values[_anchorKey] ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0);
    return (count.clamp(0, max), anchor);
  }

  Future<void> _write(int count, DateTime anchor) async {
    await app.batch((b) {
      b.insertAllOnConflictUpdate(app.settings, [
        SettingsCompanion.insert(key: _countKey, value: '$count'),
        SettingsCompanion.insert(key: _anchorKey, value: anchor.toIso8601String()),
      ]);
    });
  }
}
