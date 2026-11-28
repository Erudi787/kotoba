import 'dart:convert';

import 'package:drift/drift.dart' show Variable;

import 'app_database.dart';
import 'settings_store.dart';
import 'study_session.dart';

/// Which cards you got wrong recently, for the quiz's "My misses" mode: a
/// "Missed" in a review (from the review log) or a wrong quiz answer (quiz
/// answers aren't reviews, so those are kept here, in the settings table).
class MissLog {
  final AppDatabase app;
  final SettingsStore _store;

  /// How far back "recently" goes.
  static const window = Duration(days: 14);

  /// Quiz misses kept at most (oldest dropped).
  static const maxQuizMisses = 200;

  static const _key = 'quiz.misses';

  MissLog(this.app) : _store = SettingsStore(app);

  static String keyOf(StudyItem item) => '${item.contentTypeLabel}:${item.contentId}';

  /// Remembers a wrong quiz answer about [item].
  Future<void> recordQuizMiss(StudyItem item, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    final entries = await _quizMisses();
    entries.removeWhere((e) => e.$1 == keyOf(item) || t.difference(e.$2) > window);
    entries.add((keyOf(item), t));
    final kept = entries.length > maxQuizMisses ? entries.sublist(entries.length - maxQuizMisses) : entries;
    await _store.set(_key, jsonEncode([for (final e in kept) [e.$1, e.$2.toIso8601String()]]));
  }

  /// Keys ("vocab:12") of cards missed in a review or the quiz within
  /// [window] of [now].
  Future<Set<String>> recentMisses({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final since = t.subtract(window);
    final rows = await app.customSelect(
      'SELECT DISTINCT c.content_type AS type, c.content_id AS id '
      'FROM review_logs l JOIN review_cards c ON c.id = l.card_id '
      'WHERE l.rating = 1 AND l.reviewed_at >= ?',
      variables: [Variable<DateTime>(since)],
    ).get();
    return {
      for (final r in rows) '${r.read<String>('type')}:${r.read<int>('id')}',
      for (final e in await _quizMisses())
        if (!e.$2.isBefore(since)) e.$1,
    };
  }

  Future<List<(String, DateTime)>> _quizMisses() async {
    try {
      final raw = await _store.get(_key);
      if (raw == null) return [];
      return [
        for (final e in jsonDecode(raw) as List)
          (e[0] as String, DateTime.parse(e[1] as String)),
      ];
    } catch (_) {
      return []; // unreadable: start afresh rather than break the quiz
    }
  }
}
