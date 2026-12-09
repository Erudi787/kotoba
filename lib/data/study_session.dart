import 'dart:convert';

import 'package:drift/drift.dart';

import '../core/fsrs.dart';
import 'app_database.dart';
import 'content_database.dart';

/// A component of a kanji, e.g. 日 (day; ニチ, ジツ / ひ) inside 明.
/// See tool/seed_db/README.md — real KRADFILE/KANJIDIC2 data, not an
/// invented "why this kanji" story.
///
/// [onyomi]/[kunyomi] are empty for pure radical/stroke shapes (⺅, 冖 ...)
/// that aren't characters in their own right and so have no reading.
class KanjiComponent {
  final String character;
  final String meaning;
  final String onyomi;
  final String kunyomi;

  const KanjiComponent({
    required this.character,
    required this.meaning,
    this.onyomi = '',
    this.kunyomi = '',
  });

  bool get hasReading => onyomi.isNotEmpty || kunyomi.isNotEmpty;

  /// On'yomi and kun'yomi as one list, "ニチ, ジツ / ひ, -び" -- the same
  /// shape the kanji step shows, with "/" separating on from kun.
  String get readings => combineReadings(onyomi, kunyomi);

  factory KanjiComponent.fromJson(Map<String, dynamic> json) => KanjiComponent(
        character: json['c'] as String,
        meaning: json['m'] as String,
        onyomi: (json['on'] as String?) ?? '',
        kunyomi: (json['kun'] as String?) ?? '',
      );
}

class KanjiFact {
  final String character;
  final String meanings;
  final String onyomi;
  final String kunyomi;
  final List<KanjiComponent> components;

  const KanjiFact({
    required this.character,
    required this.meanings,
    required this.onyomi,
    required this.kunyomi,
    required this.components,
  });

  factory KanjiFact.fromRow(KanjiData row) {
    // `components` is a JSON list written by tool/seed_db/build_content_db.py,
    // or '' for an atomic kanji with nothing to break down.
    final components = row.components.isEmpty
        ? const <KanjiComponent>[]
        : [
            for (final e in jsonDecode(row.components) as List<dynamic>)
              KanjiComponent.fromJson(e as Map<String, dynamic>),
          ];
    return KanjiFact(
      character: row.character,
      meanings: row.meanings,
      onyomi: row.onyomi,
      kunyomi: row.kunyomi,
      components: components,
    );
  }
}

/// [user] is a word the learner added from the Dictionary; its text lives in
/// the app database (`user_words`), not the bundled content database.
enum ContentKind { vocab, kanji, user }

/// Misses after which a card counts as struggling ("tricky").
const strugglingLapses = 3;

/// How many tricky words Home lists.
const maxStruggling = 5;

/// One reviewable item for the session: either a vocab word or a
/// standalone kanji. [isNew] means it has no review_cards row yet, so the
/// UI should show the learn walkthrough before the first graded rep.
class StudyItem {
  final ContentKind kind;
  final int contentId;
  final String headword;
  final String reading;
  final String meaning;
  final bool isNew;
  final CardState state;

  /// Component kanji of a vocab word's headword, for the learn flow.
  /// Empty for kana-only words and for kanji-kind items (already atomic).
  final List<KanjiFact> kanjiBreakdown;

  const StudyItem({
    required this.kind,
    required this.contentId,
    required this.headword,
    required this.reading,
    required this.meaning,
    required this.isNew,
    required this.state,
    required this.kanjiBreakdown,
  });

  /// What goes in `review_cards.content_type`.
  /// A card you keep failing ([strugglingLapses]+ "Missed"): it gets extra
  /// help (kanji breakdown and an example sentence) when it comes up.
  bool get struggling => state.lapses >= strugglingLapses;

  String get contentTypeLabel => switch (kind) {
        ContentKind.vocab => 'vocab',
        ContentKind.kanji => 'kanji',
        ContentKind.user => 'user',
      };
}

bool isKanjiChar(String ch) {
  final cp = ch.runes.first;
  return (cp >= 0x4e00 && cp <= 0x9fff) || (cp >= 0x3400 && cp <= 0x4dbf);
}

String combineReadings(String onyomi, String kunyomi) {
  final parts = [
    if (onyomi.isNotEmpty) onyomi,
    if (kunyomi.isNotEmpty) kunyomi,
  ];
  return parts.join(' / ');
}

/// Builds a study queue (due reviews first, filled out with new words) and
/// grades items against [Fsrs], persisting the result to [app].
class StudySession {
  final ContentDatabase content;
  final AppDatabase app;
  final Fsrs _fsrs = Fsrs();

  StudySession({required this.content, required this.app});

  Future<List<StudyItem>> buildQueue({int cap = 15, DateTime? now}) async {
    final t = now ?? DateTime.now();
    final due = await _dueItems(t, cap);
    final remaining = cap - due.length;
    final fresh = remaining > 0 ? await _newItems(remaining) : <StudyItem>[];
    return [...due, ...fresh];
  }

  Future<List<StudyItem>> _dueItems(DateTime now, int cap) async {
    final rows = await (app.select(app.reviewCards)
          ..where((t) => t.due.isSmallerOrEqualValue(now))
          ..orderBy([(t) => OrderingTerm(expression: t.due)])
          ..limit(cap))
        .get();

    final items = <StudyItem>[];
    for (final row in rows) {
      final item = await _fromReviewCard(row);
      if (item != null) items.add(item);
    }
    return items;
  }

  Future<StudyItem?> _fromReviewCard(ReviewCard row) async {
    final state = CardState(
      stability: row.stability,
      difficulty: row.difficulty,
      due: row.due,
      lastReviewedAt: row.lastReviewedAt,
      reps: row.reps,
      lapses: row.lapses,
    );

    if (row.contentType == 'vocab') {
      final v = await (content.select(content.vocab)
            ..where((t) => t.id.equals(row.contentId)))
          .getSingleOrNull();
      if (v == null) return null;
      return StudyItem(
        kind: ContentKind.vocab,
        contentId: v.id,
        headword: v.kanjiForm ?? v.reading,
        reading: v.reading,
        meaning: v.meaning,
        isNew: false,
        state: state,
        kanjiBreakdown: await _kanjiBreakdownFor(v.kanjiForm),
      );
    } else if (row.contentType == 'user') {
      final w = await (app.select(app.userWords)..where((t) => t.id.equals(row.contentId)))
          .getSingleOrNull();
      return w == null ? null : await _fromUserWord(w, isNew: false, state: state);
    } else {
      final k = await (content.select(content.kanji)
            ..where((t) => t.id.equals(row.contentId)))
          .getSingleOrNull();
      if (k == null) return null;
      return StudyItem(
        kind: ContentKind.kanji,
        contentId: k.id,
        headword: k.character,
        reading: combineReadings(k.onyomi, k.kunyomi),
        meaning: k.meanings,
        isNew: false,
        state: state,
        kanjiBreakdown: const [],
      );
    }
  }

  Future<StudyItem> _fromUserWord(UserWord w, {required bool isNew, CardState? state}) async {
    return StudyItem(
      kind: ContentKind.user,
      contentId: w.id,
      headword: w.headword,
      reading: w.reading,
      meaning: w.meaning,
      isNew: isNew,
      state: state ?? CardState.fresh(),
      // Same kanji breakdown as bundled vocab, for the kanji we have data on.
      kanjiBreakdown: w.headword == w.reading ? const [] : await _kanjiBreakdownFor(w.headword),
    );
  }

  Future<List<KanjiFact>> _kanjiBreakdownFor(String? kanjiForm) async {
    if (kanjiForm == null) return const [];
    final facts = <KanjiFact>[];
    final seen = <String>{};
    for (final ch in kanjiForm.split('')) {
      if (!isKanjiChar(ch) || !seen.add(ch)) continue;
      final row = await (content.select(content.kanji)
            ..where((t) => t.character.equals(ch)))
          .getSingleOrNull();
      if (row != null) facts.add(KanjiFact.fromRow(row));
    }
    return facts;
  }

  Future<Set<int>> _reviewedIds(String contentType) async {
    final rows = await (app.select(app.reviewCards)
          ..where((t) => t.contentType.equals(contentType)))
        .get();
    return rows.map((r) => r.contentId).toSet();
  }

  Future<List<StudyItem>> _newItems(int count) async {
    // Words the learner added themselves come first: they asked for them.
    final reviewedUser = await _reviewedIds('user');
    final addedWords = await (app.select(app.userWords)
          ..where((t) => reviewedUser.isEmpty ? const Constant(true) : t.id.isNotIn(reviewedUser))
          ..orderBy([(t) => OrderingTerm(expression: t.addedAt), (t) => OrderingTerm(expression: t.id)])
          ..limit(count))
        .get();
    final items = <StudyItem>[
      for (final w in addedWords) await _fromUserWord(w, isNew: true),
    ];
    if (items.length >= count) return items;
    count -= items.length;

    final reviewedVocab = await _reviewedIds('vocab');
    final reviewedKanji = await _reviewedIds('kanji');

    final newVocab = await _fetchNewVocab(reviewedVocab, count);
    final newKanji = await _fetchNewKanji(reviewedKanji, count);

    final bundled = <StudyItem>[];
    var vi = 0, ki = 0;
    while (bundled.length < count && (vi < newVocab.length || ki < newKanji.length)) {
      if (vi < newVocab.length) {
        bundled.add(await _fromVocabRow(newVocab[vi++], isNew: true));
      }
      if (bundled.length >= count) break;
      if (ki < newKanji.length) {
        bundled.add(_fromKanjiRow(newKanji[ki++], isNew: true));
      }
    }
    return [...items, ...bundled];
  }

  Future<StudyItem> _fromVocabRow(VocabData v, {required bool isNew}) async {
    return StudyItem(
      kind: ContentKind.vocab,
      contentId: v.id,
      headword: v.kanjiForm ?? v.reading,
      reading: v.reading,
      meaning: v.meaning,
      isNew: isNew,
      state: CardState.fresh(),
      kanjiBreakdown: await _kanjiBreakdownFor(v.kanjiForm),
    );
  }

  StudyItem _fromKanjiRow(KanjiData k, {required bool isNew}) {
    return StudyItem(
      kind: ContentKind.kanji,
      contentId: k.id,
      headword: k.character,
      reading: combineReadings(k.onyomi, k.kunyomi),
      meaning: k.meanings,
      isNew: isNew,
      state: CardState.fresh(),
      kanjiBreakdown: const [],
    );
  }

  /// New words come most-common-first, across both JLPT tiers. The tier
  /// itself is only a rough heuristic for vocab (see tool/seed_db), and
  /// taking N5 strictly before N4 would mean working through ~6,000
  /// mostly-uncommon "N5" words (every kana-only word with a priority tag
  /// lands there) before the first genuinely common N4 one. Unranked words
  /// go last; ties fall back to id.
  Future<List<VocabData>> _fetchNewVocab(Set<int> excluded, int count) async {
    final query = content.select(content.vocab)
      ..where((t) => excluded.isEmpty ? const Constant(true) : t.id.isNotIn(excluded))
      ..orderBy([
        (t) => OrderingTerm(expression: t.frequencyRank, nulls: NullsOrder.last),
        (t) => OrderingTerm(expression: t.id),
      ])
      ..limit(count);
    return query.get();
  }

  /// The kanji set is small (654) and its tiers are real (KANJIDIC2's legacy
  /// JLPT tag; N3 is the most frequent half of its old level 2), so unlike
  /// vocab this goes N5, then N4, then N3, most-common first within a tier.
  /// Unranked kanji go last; ties fall back to id.
  Future<List<KanjiData>> _fetchNewKanji(Set<int> excluded, int count) async {
    final result = <KanjiData>[];
    for (final tier in ['N5', 'N4', 'N3']) {
      final remaining = count - result.length;
      if (remaining <= 0) break;
      final query = content.select(content.kanji)
        ..where((t) {
          final tierMatch = t.jlptLevel.equals(tier);
          return excluded.isEmpty ? tierMatch : tierMatch & t.id.isNotIn(excluded);
        })
        ..orderBy([
          (t) => OrderingTerm(expression: t.frequencyRank, nulls: NullsOrder.last),
          (t) => OrderingTerm(expression: t.id),
        ])
        ..limit(remaining);
      result.addAll(await query.get());
    }
    return result;
  }

  /// Every card you've started learning, as study items with their current
  /// state (what the quiz draws on). Cards whose content has gone are skipped.
  Future<List<StudyItem>> metItems() async {
    final rows = await app.select(app.reviewCards).get();
    final items = <StudyItem>[];
    for (final row in rows) {
      final item = await _fromReviewCard(row);
      if (item != null) items.add(item);
    }
    return items;
  }

  /// Makes [item]'s card due now if it was scheduled later: a quiz miss is a
  /// sign it needs another look soon. Nothing else about the card changes,
  /// and no review is logged (a quiz isn't a review and doesn't touch the
  /// streak). No-op for a card that's already due or doesn't exist.
  Future<void> pullForward(StudyItem item, {DateTime? now}) async {
    final t = now ?? DateTime.now();
    await (app.update(app.reviewCards)
          ..where((c) =>
              c.contentType.equals(item.contentTypeLabel) &
              c.contentId.equals(item.contentId) &
              c.due.isBiggerThanValue(t)))
        .write(ReviewCardsCompanion(due: Value(t)));
  }

  /// Grades [item], updates its FSRS state, and persists both the card
  /// state and a review log row.
  Future<CardState> grade(StudyItem item, Rating rating, {DateTime? now}) async {
    final newState = _fsrs.review(item.state, rating, now: now);
    final contentType = item.contentTypeLabel;

    // insertOnConflictUpdate alone targets the autoincrement `id` (never
    // set on insert, so it never collides) while the real uniqueness
    // constraint is on (contentType, contentId) -- without an explicit
    // conflict target, SQLite still enforces that constraint and throws
    // on the second review of the same card. Target it explicitly.
    await app.into(app.reviewCards).insert(
          ReviewCardsCompanion(
            contentType: Value(contentType),
            contentId: Value(item.contentId),
            stability: Value(newState.stability),
            difficulty: Value(newState.difficulty),
            due: Value(newState.due),
            lastReviewedAt: Value(newState.lastReviewedAt),
            reps: Value(newState.reps),
            lapses: Value(newState.lapses),
          ),
          onConflict: DoUpdate(
            (old) => ReviewCardsCompanion.custom(
              stability: Constant(newState.stability),
              difficulty: Constant(newState.difficulty),
              due: Constant(newState.due),
              lastReviewedAt: newState.lastReviewedAt == null
                  ? const Constant(null)
                  : Constant(newState.lastReviewedAt),
              reps: Constant(newState.reps),
              lapses: Constant(newState.lapses),
            ),
            target: [app.reviewCards.contentType, app.reviewCards.contentId],
          ),
        );

    final cardRow = await (app.select(app.reviewCards)
          ..where((t) => t.contentType.equals(contentType) & t.contentId.equals(item.contentId)))
        .getSingle();

    await app.into(app.reviewLogs).insert(
          ReviewLogsCompanion.insert(
            cardId: cardRow.id,
            rating: rating.index + 1,
            elapsedDaysSincePrior: item.state.lastReviewedAt == null
                ? 0
                : newState.lastReviewedAt!.difference(item.state.lastReviewedAt!).inDays,
          ).copyWith(
            // The review's own time (what [now] says), not the database
            // clock, so the log and the card agree.
            reviewedAt: Value(newState.lastReviewedAt ?? DateTime.now()),
          ),
        );

    return newState;
  }

  /// Consecutive-day count ending at the most recent day with at least one
  /// review — doesn't reset on a missed day, just stops climbing. Whether
  /// that most recent active day is today tells the UI to show it lit vs
  /// dimmed. See README's "soft streaks" design principle.
  Future<StreakInfo> streak({DateTime? now}) async {
    final t = now ?? DateTime.now();
    final logs = await app.select(app.reviewLogs).get();
    if (logs.isEmpty) return const StreakInfo(count: 0, activeToday: false);

    final days = <DateTime>{};
    for (final log in logs) {
      final d = log.reviewedAt;
      days.add(DateTime(d.year, d.month, d.day));
    }
    final sortedDays = days.toList()..sort((a, b) => b.compareTo(a));

    var count = 1;
    var cursor = sortedDays.first;
    for (var i = 1; i < sortedDays.length; i++) {
      final expectedPrev = cursor.subtract(const Duration(days: 1));
      if (sortedDays[i] == expectedPrev) {
        count++;
        cursor = sortedDays[i];
      } else {
        break;
      }
    }

    final today = DateTime(t.year, t.month, t.day);
    return StreakInfo(count: count, activeToday: sortedDays.first == today);
  }

  /// What the Home screen shows without building a whole session: how many
  /// cards are due, how many new ones the next session would add, how many
  /// reviews already happened today, and the streak.
  Future<TodaySummary> todaySummary({int cap = 15, DateTime? now}) async {
    final t = now ?? DateTime.now();

    final dueCount = await _count(
      app,
      app.reviewCards,
      app.reviewCards.due.isSmallerOrEqualValue(t),
    );
    final startOfToday = DateTime(t.year, t.month, t.day);
    final reviewedToday = await _count(
      app,
      app.reviewLogs,
      app.reviewLogs.reviewedAt.isBiggerOrEqualValue(startOfToday),
    );

    // A session is due cards first, then new ones to fill the cap.
    final reviewedVocab = (await _reviewedIds('vocab')).length;
    final reviewedKanji = (await _reviewedIds('kanji')).length;
    final reviewedUser = (await _reviewedIds('user')).length;
    final availableNew = await _count(content, content.vocab, null) +
        await _count(content, content.kanji, null) +
        await _count(app, app.userWords, null) -
        reviewedVocab -
        reviewedKanji -
        reviewedUser;
    final room = cap - (dueCount < cap ? dueCount : cap);
    final newCount = availableNew < room ? availableNew : room;

    // When the next review comes up (earliest due date still in the future).
    final earliest = app.reviewCards.due.min();
    final nextDue = await (app.selectOnly(app.reviewCards)
          ..addColumns([earliest])
          ..where(app.reviewCards.due.isBiggerThanValue(t)))
        .map((r) => r.read(earliest))
        .getSingle();

    return TodaySummary(
      dueCount: dueCount,
      newCount: newCount < 0 ? 0 : newCount,
      reviewedToday: reviewedToday,
      totalCards: reviewedVocab + reviewedKanji + reviewedUser,
      nextDue: nextDue,
      streak: await streak(now: t),
      recentDays: await _recentDays(t, weekDays),
      metToday: await _metToday(t),
      struggling: await _struggling(),
    );
  }

  /// Whether you studied on each of the last [days] days, oldest first and
  /// ending with today. A missed day is just an empty slot, never a penalty.
  Future<List<bool>> _recentDays(DateTime now, int days) async {
    final first = DateTime(now.year, now.month, now.day - (days - 1));
    final logs = await (app.select(app.reviewLogs)
          ..where((l) => l.reviewedAt.isBiggerOrEqualValue(first)))
        .get();
    final studied = {
      for (final l in logs) DateTime(l.reviewedAt.year, l.reviewedAt.month, l.reviewedAt.day),
    };
    return [
      for (var i = 0; i < days; i++)
        studied.contains(DateTime(first.year, first.month, first.day + i)),
    ];
  }

  /// Words and kanji whose very first review was today, in the order you met
  /// them (a card you've seen before and merely reviewed again doesn't count).
  Future<List<MetWord>> _metToday(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day);
    final todays = await (app.select(app.reviewLogs)
          ..where((l) => l.reviewedAt.isBiggerOrEqualValue(start))
          ..orderBy([(l) => OrderingTerm(expression: l.reviewedAt)]))
        .get();
    if (todays.isEmpty) return const [];

    final ids = todays.map((l) => l.cardId).toSet();
    final earlier = await (app.select(app.reviewLogs)
          ..where((l) => l.cardId.isIn(ids) & l.reviewedAt.isSmallerThanValue(start)))
        .get();
    final seenBefore = earlier.map((l) => l.cardId).toSet();

    final firstTimeIds = <int>[];
    for (final l in todays) {
      if (!seenBefore.contains(l.cardId) && !firstTimeIds.contains(l.cardId)) {
        firstTimeIds.add(l.cardId);
      }
    }
    if (firstTimeIds.isEmpty) return const [];

    final cards = await (app.select(app.reviewCards)..where((c) => c.id.isIn(firstTimeIds))).get();
    final byId = {for (final c in cards) c.id: c};

    final met = <MetWord>[];
    for (final id in firstTimeIds) {
      final card = byId[id];
      if (card == null) continue;
      final word = await _metWordFor(card);
      if (word != null) met.add(word);
    }
    return met;
  }

  Future<List<MetWord>> _struggling() async {
    final cards = await (app.select(app.reviewCards)
          ..where((c) => c.lapses.isBiggerOrEqualValue(strugglingLapses))
          ..orderBy([(c) => OrderingTerm.desc(c.lapses), (c) => OrderingTerm(expression: c.id)])
          ..limit(maxStruggling))
        .get();
    final words = <MetWord>[];
    for (final c in cards) {
      final w = await _metWordFor(c);
      if (w != null) words.add(w);
    }
    return words;
  }

  Future<MetWord?> _metWordFor(ReviewCard card) async {
    if (card.contentType == 'vocab') {
      final v = await (content.select(content.vocab)..where((t) => t.id.equals(card.contentId)))
          .getSingleOrNull();
      return v == null
          ? null
          : MetWord(
              kind: ContentKind.vocab,
              headword: v.kanjiForm ?? v.reading,
              meaning: v.meaning,
            );
    }
    if (card.contentType == 'user') {
      final w = await (app.select(app.userWords)..where((t) => t.id.equals(card.contentId)))
          .getSingleOrNull();
      return w == null
          ? null
          : MetWord(kind: ContentKind.user, headword: w.headword, meaning: w.meaning);
    }
    final k = await (content.select(content.kanji)..where((t) => t.id.equals(card.contentId)))
        .getSingleOrNull();
    return k == null
        ? null
        : MetWord(kind: ContentKind.kanji, headword: k.character, meaning: k.meanings);
  }

  Future<int> _count<T extends HasResultSet, D>(
    GeneratedDatabase db,
    ResultSetImplementation<T, D> table,
    Expression<bool>? where,
  ) async {
    final c = countAll();
    final query = db.selectOnly(table)..addColumns([c]);
    if (where != null) query.where(where);
    return (await query.map((r) => r.read(c)!).getSingle());
  }
}

class TodaySummary {
  final int dueCount;
  final int newCount;
  final int reviewedToday;

  /// Cards you've started learning (everything with a review state).
  final int totalCards;

  /// The earliest due date that's still in the future, or null if none.
  final DateTime? nextDue;
  final StreakInfo streak;

  /// Whether you studied on each of the last [weekDays] days, oldest first,
  /// last entry = today.
  final List<bool> recentDays;

  /// Words and kanji you met for the first time today.
  final List<MetWord> metToday;

  /// Your trickiest cards ([strugglingLapses]+ misses), most-missed first,
  /// at most [maxStruggling].
  final List<MetWord> struggling;

  const TodaySummary({
    required this.dueCount,
    required this.newCount,
    required this.reviewedToday,
    required this.totalCards,
    required this.nextDue,
    required this.streak,
    required this.recentDays,
    required this.metToday,
    this.struggling = const [],
  });

  /// Nothing to review and nothing new to introduce.
  bool get isEmpty => dueCount == 0 && newCount == 0;
}

/// How many days the Home screen's recent-days row covers.
const weekDays = 7;

/// A word or kanji you met for the first time today.
class MetWord {
  final ContentKind kind;
  final String headword;
  final String meaning;

  const MetWord({required this.kind, required this.headword, required this.meaning});
}

class StreakInfo {
  final int count;
  final bool activeToday;
  const StreakInfo({required this.count, required this.activeToday});
}
