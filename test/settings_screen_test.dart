import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show LinearProgressIndicator, MaterialApp, Scrollable;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/backup.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/features/settings/settings_screen.dart';
import 'package:kotoba/main.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late Directory tmp;
  late Directory exportDir;
  late Directory safetyDir;
  late AppDatabase app;
  final shared = <File>[];
  String? picked;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kotoba_settings');
    exportDir = Directory('${tmp.path}/export')..createSync();
    safetyDir = Directory('${tmp.path}/docs')..createSync();
    app = AppDatabase.forTesting(NativeDatabase(File('${tmp.path}/live.sqlite')));
    shared.clear();
    picked = null;
  });

  tearDown(() async {
    await app.close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> seedCards(int n, {int from = 1}) async {
    for (var i = 0; i < n; i++) {
      final id = await app.into(app.reviewCards).insert(ReviewCardsCompanion.insert(contentType: 'vocab', contentId: from + i));
      await app.into(app.reviewLogs).insert(ReviewLogsCompanion.insert(cardId: id, rating: 3, elapsedDaysSincePrior: 0)
          .copyWith(reviewedAt: Value(DateTime(2026, 3, 1, 9))));
    }
  }

  Future<int> cardCount() async => (await app.select(app.reviewCards).get()).length;

  /// Lets real file and database work finish, then redraws.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Settings is a long list: scroll a row into view, then tap it.
  Future<void> tapRow(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(find.text(text), 150, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text(text));
    await tester.pump();
    await tester.tap(find.text(text));
  }

  Future<void> launch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: SettingsScreen(
        appDb: app,
        share: (f) async => shared.add(f),
        pick: () async => picked,
        exportDir: () async => exportDir,
        safetyDir: () async => safetyDir,
      ),
    ));
    await settle(tester);
  }

  testWidgets('Home has a settings button that opens Settings', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(KotobaApp(contentDb: ContentDatabase.forTesting(NativeDatabase.memory()), appDb: app));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    for (final row in ['Cards per session', 'Theme', 'Show romaji', 'Export backup', 'Restore from backup', 'Credits & licences']) {
      await tester.scrollUntilVisible(find.text(row), 150, scrollable: find.byType(Scrollable).first);
      expect(find.text(row), findsOneWidget, reason: row);
    }
  });

  testWidgets('Export hands a backup of your progress to the share sheet', (tester) async {
    await tester.runAsync(() => seedCards(3));
    await launch(tester);
    await tapRow(tester, 'Export backup');
    await settle(tester);

    expect(shared, hasLength(1));
    expect(shared.single.path, contains('kotoba-backup-'));
    expect(Backups(app).inspect(shared.single.path).cards, 3);
  });

  testWidgets('Restore shows both sides, replaces on confirm, and can be undone', (tester) async {
    await tester.runAsync(() async {
      await seedCards(2);
      picked = (await Backups(app).export(exportDir)).path; // a backup with 2 cards
      await seedCards(3, from: 100); // now 5 on the phone
    });
    await launch(tester);
    expect(find.text('Undo last restore'), findsNothing);

    await tapRow(tester, 'Restore from backup');
    await settle(tester);
    expect(find.text('Replace your progress?'), findsOneWidget);
    expect(find.textContaining('On this phone now: 5 cards'), findsOneWidget);
    expect(find.textContaining('In the backup: 2 cards'), findsOneWidget);

    await tester.tap(find.text('Replace'));
    await settle(tester);
    expect(await tester.runAsync(cardCount), 2);
    expect(find.text('Restored: 2 cards.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing, reason: 'not stuck busy');

    // Undo brings the 5 back.
    await settle(tester); // the undo copy is looked for after the restore
    await tester.scrollUntilVisible(find.text('Undo last restore'), 150, scrollable: find.byType(Scrollable).first);
    expect(find.text('Undo last restore'), findsOneWidget);
    await tapRow(tester, 'Undo last restore');
    await settle(tester);
    expect(find.textContaining('Before the restore: 5 cards'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await settle(tester);
    expect(await tester.runAsync(cardCount), 5);
    expect(find.text('Back to how it was.'), findsOneWidget);
  });

  testWidgets('Cancel changes nothing', (tester) async {
    await tester.runAsync(() async {
      await seedCards(2);
      picked = (await Backups(app).export(exportDir)).path;
      await seedCards(3, from: 100);
    });
    await launch(tester);
    await tapRow(tester, 'Restore from backup');
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(await tester.runAsync(cardCount), 5);
    expect(find.text('Undo last restore'), findsNothing);
  });

  testWidgets('a file that is not a backup is refused with a plain message', (tester) async {
    await tester.runAsync(() async {
      await seedCards(2);
      picked = (File('${tmp.path}/notes.txt')..writeAsStringSync('hello')).path;
    });
    await launch(tester);
    await tapRow(tester, 'Restore from backup');
    await settle(tester);
    expect(find.textContaining("isn't a database"), findsOneWidget);
    expect(find.text('Replace your progress?'), findsNothing);
    expect(await tester.runAsync(cardCount), 2);
  });

  testWidgets('cancelling the file picker does nothing', (tester) async {
    await launch(tester);
    await tapRow(tester, 'Restore from backup');
    await settle(tester);
    expect(find.text('Replace your progress?'), findsNothing);
  });
}
