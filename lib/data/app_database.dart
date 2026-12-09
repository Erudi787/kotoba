import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

/// FSRS scheduling state for one reviewable item (vocab or kanji card).
/// One row per card the user has ever seen; new cards aren't inserted
/// here until first review.
class ReviewCards extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// 'vocab' or 'kanji' — which content table [contentId] points into.
  TextColumn get contentType => text()();
  IntColumn get contentId => integer()();

  RealColumn get stability => real().withDefault(const Constant(0))();
  RealColumn get difficulty => real().withDefault(const Constant(0))();
  DateTimeColumn get due => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get lastReviewedAt => dateTime().nullable()();
  IntColumn get reps => integer().withDefault(const Constant(0))();
  IntColumn get lapses => integer().withDefault(const Constant(0))();

  @override
  List<Set<Column>> get uniqueKeys => [
        {contentType, contentId},
      ];
}

/// One row per review event — kept for FSRS parameter tuning later
/// and for streak/history stats. Not read on the hot review-loop path.
class ReviewLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get cardId => integer().references(ReviewCards, #id)();
  DateTimeColumn get reviewedAt => dateTime().withDefault(currentDateAndTime)();

  /// 1=again, 2=hard, 3=good, 4=easy (FSRS rating scale).
  IntColumn get rating => integer()();
  IntColumn get elapsedDaysSincePrior => integer()();
}

/// Words you looked up in the Dictionary, newest first. One row per word:
/// looking one up again just moves it to the top. The headword/reading/meaning
/// are copied in so the list can be drawn without opening the 73 MB dictionary.
class RecentLookups extends Table {
  /// JMdict's entry number (`entry.id` in the dictionary database).
  IntColumn get entryId => integer()();
  TextColumn get headword => text()();
  TextColumn get reading => text()();
  TextColumn get meaning => text()();
  DateTimeColumn get lookedUpAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column> get primaryKey => {entryId};
}

/// Dictionary words you chose to study ("Add to my study list"). They aren't in
/// the bundled study deck, so the text is copied in here; reviewing one creates
/// an ordinary [ReviewCards] row with contentType 'user' and contentId = [id].
class UserWords extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// JMdict's entry number. Unique: a word can only be on the list once.
  IntColumn get entryId => integer().unique()();
  TextColumn get headword => text()();
  TextColumn get reading => text()();
  TextColumn get meaning => text()();
  DateTimeColumn get addedAt => dateTime().withDefault(currentDateAndTime)();
}

/// Small app state that isn't study data: quiz hints left and when they last
/// refilled, later the quiz mode you picked. Plain key/value text, so adding a
/// setting never needs another migration.
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [ReviewCards, ReviewLogs, RecentLookups, UserWords, Settings])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// For tests: pass e.g. `NativeDatabase.memory()` and drift creates the
  /// schema fresh, no on-disk file or asset loading involved.
  AppDatabase.forTesting(super.executor);

  /// v2 adds [RecentLookups] and [UserWords]. This file holds your real review
  /// history, so the upgrade is purely additive: it creates the two new tables
  /// and touches nothing else. To revert by hand (e.g. downgrading the app):
  ///
  ///     DROP TABLE recent_lookups; DROP TABLE user_words; PRAGMA user_version = 1;
  ///
  /// (Do that only after deleting any review_cards rows with content_type 'user',
  /// or they'd point at words that no longer exist.)
  ///
  /// v3 adds [Settings], also purely additive. To revert by hand:
  ///
  ///     DROP TABLE settings; PRAGMA user_version = 2;
  @override
  int get schemaVersion => 3;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await m.createTable(recentLookups);
            await m.createTable(userWords);
          }
          if (from < 3) {
            await m.createTable(settings);
          }
        },
      );
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'kotoba_review_state.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
