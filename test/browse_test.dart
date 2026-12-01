import 'dart:io';

import 'dart:ui' show Size;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show ActionChip, ChoiceChip, CircularProgressIndicator, ListView, MaterialApp, Offset, Scrollable, Switch, Text, Widget;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/kana.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_activity.dart';
import 'package:kotoba/data/dictionary_models.dart';
import 'package:kotoba/features/dictionary/browse_screens.dart';

/// Browsing the dictionary like a book, against the real shipped data.
void main() {
  late Directory tmp;
  late DictionaryDatabase db;

  setUpAll(() async {
    tmp = Directory.systemTemp.createTempSync('kotoba_browse');
    final file = File('${tmp.path}/dictionary.sqlite');
    final sentences = File('${tmp.path}/sentences.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), file);
    await DictionaryDatabase.inflate(File('assets/seed/sentences.sqlite.gz').openRead(), sentences);
    db = DictionaryDatabase.openFile(file.path, sentencesPath: sentences.path);
  });

  tearDownAll(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  List<String> headwords(BrowseIndex i) => [for (final h in db.hitsFor(i.ids)) h.headword];

  group('kanaRow', () {
    test('files readings the way a Japanese dictionary does', () {
      expect(kanaRow('あさ'), 'あ');
      expect(kanaRow('がっこう'), 'か', reason: 'voiced sounds file with their plain row');
      expect(kanaRow('ぱん'), 'は');
      expect(kanaRow('じしょ'), 'さ');
      expect(kanaRow('ゆめ'), 'や');
      expect(kanaRow('わたし'), 'わ');
      expect(kanaRow(toHiragana('テレビ')), 'た', reason: 'katakana files with hiragana');
      expect(kanaRow('Ａ'), '#');
      expect(kanaRow(''), '#');
    });
  });

  group('browse', () {
    test('every category has entries', () {
      for (final c in BrowseCategory.values) {
        expect(db.browse(c, includeRare: c.rareByDefault).length, greaterThan(0), reason: c.name);
      }
    });

    test('in dictionary order, with jump points at each kana row', () {
      final i = db.browse(BrowseCategory.adverbs);
      for (var k = 1; k < i.length; k++) {
        expect(i.readings[k - 1].compareTo(i.readings[k]), lessThanOrEqualTo(0), reason: '${i.readings[k - 1]} > ${i.readings[k]}');
      }
      expect(i.sections.first.$1, 'あ');
      expect(i.sections.first.$2, 0);
      for (final (row, start) in i.sections) {
        expect(kanaRow(i.readings[start]), row);
        if (start > 0) expect(kanaRow(i.readings[start - 1]), isNot(row), reason: 'a section starts where its row starts');
      }
      final rows = [for (final s in i.sections) s.$1];
      expect(rows, [for (final r in kanaRowOrder) if (rows.contains(r)) r], reason: 'rows in あかさたな order');
    });

    test('categories hold what they say', () {
      expect(headwords(db.browse(BrowseCategory.verbs)), containsAll(['食べる', '行く', '話す']));
      expect(headwords(db.browse(BrowseCategory.iAdjectives)), containsAll(['高い', '新しい']));
      expect(headwords(db.browse(BrowseCategory.naAdjectives)), contains('静か'));
      expect(headwords(db.browse(BrowseCategory.counters)), contains('匹'));
      expect(headwords(db.browse(BrowseCategory.loanwords)), contains('テレビ'));
      final verbs = headwords(db.browse(BrowseCategory.verbs));
      expect(verbs, isNot(contains('勉強')), reason: 'a noun that takes する is not itself a verb');
    });

    test('common words only, unless rare ones are asked for', () {
      final common = db.browse(BrowseCategory.idioms);
      final all = db.browse(BrowseCategory.idioms, includeRare: true);
      expect(all.length, greaterThan(common.length));
      expect(db.hitsFor(common.ids).every((h) => h.common), isTrue);
      expect(db.browse(BrowseCategory.words, includeRare: true).length, db.browse(BrowseCategory.words).length,
          reason: 'the all-words list stays common only');
      expect(BrowseCategory.proverbs.rareByDefault, isTrue);
      expect(db.browse(BrowseCategory.proverbs, includeRare: true).length, greaterThan(100));
    });

    test('hitsFor keeps the order it was given', () {
      final i = db.browse(BrowseCategory.particles);
      final page = i.ids.reversed.take(5).toList();
      expect([for (final h in db.hitsFor(page)) h.id], page);
      expect(db.hitsFor(const []), isEmpty);
    });
  });

  test('in the background: the same list, and cached', () async {
    final direct = db.browse(BrowseCategory.adverbs);
    final first = await db.browseInBackground(BrowseCategory.adverbs);
    expect(first.ids, direct.ids);
    expect(first.sections, direct.sections);
    expect(identical(await db.browseInBackground(BrowseCategory.adverbs), first), isTrue, reason: 'cached');
    final rare = await db.browseInBackground(BrowseCategory.adverbs, includeRare: true);
    expect(rare.length, greaterThan(first.length), reason: 'rare is cached separately');
    expect(await db.sentenceOrderInBackground(), db.sentenceOrder());
  });

  group('kanji by school grade', () {
    test('grade 1 is the 80 first-year kanji, most frequent first', () {
      final g1 = db.kanjiIn(KanjiGroup.grade1);
      expect(g1, hasLength(80));
      expect(g1.map((k) => k.character), containsAll(['一', '日', '月', '山', '川']));
      expect(g1.first.meanings, isNotEmpty);
    });

    test('every group has kanji', () {
      for (final g in KanjiGroup.values) {
        expect(db.kanjiIn(g), isNotEmpty, reason: g.label);
      }
    });
  });

  group('sentences', () {
    test('shortest first, each linked to a word', () {
      final order = db.sentenceOrder();
      expect(order.length, greaterThan(60000));
      final page = db.sentencesFor(order.take(30).toList());
      expect(page, hasLength(30));
      for (var k = 1; k < page.length; k++) {
        expect(page[k - 1].sentence.japanese.length, lessThanOrEqualTo(page[k].sentence.japanese.length));
      }
      expect(page.every((s) => s.headword.isNotEmpty && s.sentence.english.isNotEmpty), isTrue);
    });

    test('starts on everyday phrases: nothing under 5 characters, nothing harsh', () {
      final order = db.sentenceOrder();
      final firstPage = db.sentencesFor(order.take(50).toList());
      expect(firstPage.first.sentence.japanese.length, greaterThanOrEqualTo(5));
      for (final s in firstPage) {
        expect(s.sentence.japanese, isNot(contains('死ね')));
      }
      // Across the whole list: no harsh phrase, but ばかり ("only") survives.
      final all = [
        for (var i = 0; i < order.length; i += 2000)
          ...db.sentencesFor(order.sublist(i, (i + 2000).clamp(0, order.length))),
      ];
      for (final w in ['死ね', '黙れ', '馬鹿', 'クソ', 'ぶっ殺']) {
        expect(all.where((s) => s.sentence.japanese.contains(w)), isEmpty, reason: w);
      }
      expect(all.where((s) => s.sentence.japanese.contains('ばかり')), isNotEmpty);
      expect(order.length, greaterThan(60000), reason: 'only a few hundred are left out');
    });

    test('Today never picks a harsh sentence either', () {
      for (var seed = 0; seed < 200; seed++) {
        final jp = db.dailyPicks(seed * 31).sentence!.sentence.japanese;
        for (final w in ['死ね', '黙れ', '馬鹿', 'クソ']) {
          expect(jp, isNot(contains(w)));
        }
      }
    });

    test('later pages come back in the order asked', () {
      final ids = db.sentenceOrder().skip(30000).take(20).toList();
      expect([for (final s in db.sentencesFor(ids)) s.sentence.id], ids);
    });
  });

  group('screens', () {
    late DictionaryActivity activity;

    setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
    setUp(() => activity = DictionaryActivity(
          app: AppDatabase.forTesting(NativeDatabase.memory()),
          content: ContentDatabase.forTesting(NativeDatabase.memory()),
        ));

    /// Lets the background isolate finish building the list.
    Future<void> loaded(WidgetTester tester) async {
      for (var i = 0; i < 100 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the list finished loading');
    }

    Future<void> show(WidgetTester tester, Widget screen, {double textScale = 1.0}) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });
      await tester.pumpWidget(MaterialApp(home: screen));
      await loaded(tester);
    }

    testWidgets('a category lists words in order; the kana bar jumps to a row', (tester) async {
      await show(tester, BrowseScreen(db: db, activity: activity, category: BrowseCategory.verbs));
      final list = find.byType(ListView).last;
      expect(find.descendant(of: list, matching: find.text('会う')), findsOneWidget, reason: 'あ row first');

      await tester.tap(find.widgetWithText(ActionChip, 'た'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: list, matching: find.text('会う')), findsNothing);
      final first = db.browse(BrowseCategory.verbs);
      final taStart = first.sections.firstWhere((s) => s.$1 == 'た').$2;
      final taWord = db.hitsFor([first.ids[taStart]]).single.headword;
      expect(find.descendant(of: list, matching: find.text(taWord)), findsOneWidget);
    });

    testWidgets('include rare words grows the list', (tester) async {
      await show(tester, BrowseScreen(db: db, activity: activity, category: BrowseCategory.idioms));
      String countLine() => tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').firstWhere((d) => d.contains('·'));
      final before = countLine();
      await tester.tap(find.byType(Switch));
      await tester.pump();
      await loaded(tester);
      expect(countLine(), isNot(before));
    });

    testWidgets('tapping a word opens its entry', (tester) async {
      await show(tester, BrowseScreen(db: db, activity: activity, category: BrowseCategory.particles));
      final first = db.hitsFor([db.browse(BrowseCategory.particles).ids.first]).single;
      await tester.tap(find.descendant(of: find.byType(ListView).last, matching: find.text(first.headword)).first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Say it'), findsWidgets, reason: 'entry page header');
    });

    testWidgets('kanji by grade: grade 1 first, other grades on tap', (tester) async {
      await show(tester, KanjiBrowseScreen(db: db, activity: activity));
      expect(find.text('80 kanji, most common first'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Grade 2'));
      await tester.pumpAndSettle();
      expect(find.text('160 kanji, most common first'), findsOneWidget);
    });

    testWidgets('sentences: shortest first, each opens its word', (tester) async {
      await show(tester, SentenceBrowseScreen(db: db, activity: activity));
      final first = db.sentencesFor([db.sentenceOrder().first]).single;
      expect(find.text(first.sentence.english), findsOneWidget);
      await tester.tap(find.text(first.sentence.english));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Say it'), findsWidgets);
    });

    for (final (name, build) in <(String, Widget Function(DictionaryActivity))>[
      ('category list', (a) => BrowseScreen(db: db, activity: a, category: BrowseCategory.phrases)),
      ('kanji grid', (a) => KanjiBrowseScreen(db: db, activity: a)),
      ('sentences', (a) => SentenceBrowseScreen(db: db, activity: a)),
    ]) {
      testWidgets('$name fits at 2x text on a small screen', (tester) async {
        await show(tester, build(activity), textScale: 2.0);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });
    }
  });
}
