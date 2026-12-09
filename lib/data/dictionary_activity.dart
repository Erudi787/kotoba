import 'package:drift/drift.dart';

import 'app_database.dart';
import 'content_database.dart';
import 'dictionary_models.dart';

/// What you *do* in the Dictionary, as opposed to the dictionary itself:
/// the words you recently looked up, and the words you've put on your study
/// list. Lives in the app's own database (kotoba_review_state.sqlite), never in
/// the read-only dictionary or content files.
class DictionaryActivity {
  final AppDatabase app;
  final ContentDatabase content;

  /// How many recent lookups to keep; older ones are dropped.
  static const maxRecents = 30;

  DictionaryActivity({required this.app, required this.content});

  // ------------------------------------------------------------- recents

  /// Most recently looked-up first.
  Future<List<RecentLookup>> recent({int limit = 12}) {
    return (app.select(app.recentLookups)
          ..orderBy([(r) => OrderingTerm.desc(r.lookedUpAt)])
          ..limit(limit))
        .get();
  }

  /// Records that [entry] was just opened. Looking the same word up again moves
  /// it to the top rather than duplicating it.
  Future<void> recordLookup(DictionaryEntry entry, {DateTime? now}) async {
    await app.into(app.recentLookups).insertOnConflictUpdate(
          RecentLookupsCompanion.insert(
            entryId: Value(entry.id),
            headword: entry.headword,
            reading: entry.reading,
            meaning: meaningSnapshot(entry),
            lookedUpAt: Value(now ?? DateTime.now()),
          ),
        );

    // Keep only the newest [maxRecents].
    final all = await (app.select(app.recentLookups)
          ..orderBy([(r) => OrderingTerm.desc(r.lookedUpAt)]))
        .get();
    if (all.length > maxRecents) {
      final stale = all.skip(maxRecents).map((r) => r.entryId).toList();
      await (app.delete(app.recentLookups)..where((r) => r.entryId.isIn(stale))).go();
    }
  }

  Future<void> clearRecents() => app.delete(app.recentLookups).go();

  // ---------------------------------------------------------- study list

  /// A short English meaning to store with a word: its first sense, up to
  /// three glosses.
  static String meaningSnapshot(DictionaryEntry entry) {
    if (entry.senses.isEmpty) return '';
    return entry.senses.first.glosses.take(3).join('; ');
  }

  /// The study-list row for a dictionary entry, or null if it isn't on the list.
  Future<UserWord?> userWord(int entryId) {
    return (app.select(app.userWords)..where((w) => w.entryId.equals(entryId))).getSingleOrNull();
  }

  /// Whether this word is already part of the bundled study deck (N5-N3), in
  /// which case it will come up on its own and doesn't need adding.
  Future<bool> isInBundledDeck(DictionaryEntry entry) async {
    final matches = await (content.select(content.vocab)
          ..where((v) => entry.headword == entry.reading
              ? v.kanjiForm.isNull() & v.reading.equals(entry.reading)
              : v.kanjiForm.equals(entry.headword))
          ..limit(1))
        .get();
    return matches.isNotEmpty;
  }

  /// Puts [entry] on the study list (a no-op if it's already there) and returns
  /// its row. It becomes a new card in the next session.
  Future<UserWord> addToStudyList(DictionaryEntry entry, {DateTime? now}) async {
    final existing = await userWord(entry.id);
    if (existing != null) return existing;
    await app.into(app.userWords).insert(
          UserWordsCompanion.insert(
            entryId: entry.id,
            headword: entry.headword,
            reading: entry.reading,
            meaning: meaningSnapshot(entry),
            addedAt: Value(now ?? DateTime.now()),
          ),
        );
    return (await userWord(entry.id))!;
  }

  /// Takes a word back off the list, but only if you haven't started studying
  /// it: once it has review history, removing it would orphan that history.
  /// Returns whether it was removed.
  Future<bool> removeFromStudyList(int entryId) async {
    final word = await userWord(entryId);
    if (word == null) return false;
    final studied = await (app.select(app.reviewCards)
          ..where((c) => c.contentType.equals('user') & c.contentId.equals(word.id)))
        .get();
    if (studied.isNotEmpty) return false;
    await (app.delete(app.userWords)..where((w) => w.id.equals(word.id))).go();
    return true;
  }
}
