import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp, Scrollable;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/study_session.dart';
import 'package:kotoba/features/review/review_screen.dart';
import 'package:kotoba/main.dart';

/// Words you keep missing ("tricky"): listed on Home, and given extra help
/// (kanji breakdown, an example sentence) on the review card.
void main() {
  late Directory tmp;
  late DictionaryDatabase dict;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_tricky');
    final file = File('${tmp.path}/dictionary.sqlite');
    final sentences = File('${tmp.path}/sentences.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), file);
    await DictionaryDatabase.inflate(File('assets/seed/sentences.sqlite.gz').openRead(), sentences);
    dict = DictionaryDatabase.openFile(file.path, sentencesPath: sentences.path);
  });

  tearDownAll(() {
    dict.close();
    tmp.deleteSync(recursive: true);
  });

  late ContentDatabase content;
  late AppDatabase app;
  final past = DateTime.now().subtract(const Duration(days: 1));

  setUp(() async {
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    app = AppDatabase.forTesting(NativeDatabase.memory());
    for (final (ch, m) in [('学', 'study, learning'), ('校', 'exam, school')]) {
      await content.into(content.kanji).insert(KanjiCompanion.insert(
            character: ch, meanings: m, onyomi: 'on', kunyomi: 'kun', jlptLevel: 'N5', components: ''));
    }
    for (final (k, r, m) in [('学校', 'がっこう', 'school'), ('先生', 'せんせい', 'teacher'), ('猫', 'ねこ', 'cat')]) {
      await content.into(content.vocab).insert(
          VocabCompanion.insert(kanjiForm: Value(k), reading: r, meaning: m, jlptLevel: 'N5'));
    }
  });

  /// A reviewed card for vocab [id] with [lapses] misses, due a day ago.
  Future<void> card(int id, {int lapses = 0}) => app.into(app.reviewCards).insert(ReviewCardsCompanion.insert(
        contentType: 'vocab',
        contentId: id,
        stability: const Value(2),
        difficulty: const Value(5),
        reps: Value(lapses + 2),
        lapses: Value(lapses),
        due: Value(past),
        lastReviewedAt: Value(past.subtract(const Duration(days: 2))),
      ));

  group('data', () {
    test('3+ misses is tricky; Home lists them most-missed first, at most 5', () async {
      await card(1, lapses: 3); // 学校
      await card(2, lapses: 7); // 先生
      await card(3, lapses: 2); // 猫: not yet
      final summary = await StudySession(content: content, app: app).todaySummary();
      expect(summary.struggling.map((w) => w.headword), ['先生', '学校']);

      final items = await StudySession(content: content, app: app).metItems();
      expect({for (final i in items) i.headword: i.struggling}, {'学校': true, '先生': true, '猫': false});
    });
  });

  void phone(WidgetTester tester, {double textScale = 1.0}) {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
  }

  Future<void> review(WidgetTester tester, {double textScale = 1.0}) async {
    phone(tester, textScale: textScale);
    await tester.pumpWidget(MaterialApp(
      home: ReviewScreen(contentDb: content, appDb: app, exampleSource: () async => dict),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  testWidgets('Home lists tricky words', (tester) async {
    await card(1, lapses: 4);
    phone(tester);
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('TRICKY WORDS'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('TRICKY WORDS'), findsOneWidget);
    expect(find.text('学校'), findsOneWidget);
  });

  testWidgets('a tricky card is marked, and its back shows the kanji and a sentence', (tester) async {
    await card(1, lapses: 3);
    await review(tester);
    expect(find.text('Tricky word'), findsOneWidget);
    expect(find.text('BUILT FROM'), findsNothing, reason: 'help only once revealed');

    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    expect(find.text('BUILT FROM'), findsOneWidget);
    expect(find.text('学'), findsOneWidget);
    expect(find.text('校'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('IN A SENTENCE'), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('IN A SENTENCE'), findsOneWidget);
  });

  testWidgets('an ordinary card has no badge and no extra help', (tester) async {
    await card(1, lapses: 1);
    await review(tester);
    expect(find.text('Tricky word'), findsNothing);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    expect(find.text('BUILT FROM'), findsNothing);
    expect(find.text('IN A SENTENCE'), findsNothing);
  });

  testWidgets('a revealed tricky card fits at 2x text on a small screen (it scrolls)', (tester) async {
    await card(1, lapses: 5);
    await review(tester, textScale: 2.0);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The rating buttons stay reachable.
    expect(find.text('Got it').hitTestable(), findsOneWidget);
  });
}
