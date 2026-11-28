import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/features/review/review_screen.dart';

/// The learn walkthrough shows one real sentence for a new word, when the
/// dictionary is ready, and is unchanged when it isn't.
void main() {
  late Directory tmp;
  late DictionaryDatabase dict;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_learn_example');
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

  Future<void> launch(WidgetTester tester, {ExampleSource? source, double textScale = 1.0}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    final content = ContentDatabase.forTesting(NativeDatabase.memory());
    final app = AppDatabase.forTesting(NativeDatabase.memory());
    for (final ch in ['学', '校']) {
      await content.into(content.kanji).insert(KanjiCompanion.insert(
            character: ch, meanings: 'meaning', onyomi: 'on', kunyomi: 'kun', jlptLevel: 'N5', components: ''));
    }
    await content.into(content.vocab).insert(VocabCompanion.insert(
          kanjiForm: const Value('学校'), reading: 'がっこう', meaning: 'school', jlptLevel: 'N5'));

    await tester.pumpWidget(MaterialApp(home: ReviewScreen(contentDb: content, appDb: app, exampleSource: source)));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pumpAndSettle();
  }

  String expectedEnglish() {
    final id = dict.entryIdFor('学校', 'がっこう')!;
    final all = dict.examples(id, limit: 5);
    return (all.where((e) => e.japanese.contains(e.surface)).firstOrNull ?? all.first).english;
  }

  testWidgets('a new word shows a real sentence using it, with its translation', (tester) async {
    await launch(tester, source: () async => dict);
    expect(find.text('New word'), findsOneWidget);
    expect(find.text('IN A SENTENCE'), findsOneWidget);
    expect(find.text(expectedEnglish()), findsOneWidget);
    expect(find.byTooltip('Say it'), findsNWidgets(2), reason: 'the word and the sentence');
  });

  testWidgets('the kanji steps have no sentence', (tester) async {
    await launch(tester, source: () async => dict);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('IN A SENTENCE'), findsNothing);
  });

  testWidgets('without the dictionary the walkthrough is as before', (tester) async {
    await launch(tester);
    expect(find.text('New word'), findsOneWidget);
    expect(find.text('IN A SENTENCE'), findsNothing);
  });

  testWidgets('a dictionary that fails to open is just no sentence', (tester) async {
    await launch(tester, source: () async => throw Exception('no dictionary'));
    expect(find.text('New word'), findsOneWidget);
    expect(find.text('IN A SENTENCE'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('fits at 2x text on a small screen', (tester) async {
    await launch(tester, source: () async => dict, textScale: 2.0);
    expect(find.text('IN A SENTENCE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
