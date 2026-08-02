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

@DriftDatabase(tables: [ReviewCards, ReviewLogs])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  /// For tests: pass e.g. `NativeDatabase.memory()` and drift creates the
  /// schema fresh, no on-disk file or asset loading involved.
  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 1;
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'kotoba_review_state.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
