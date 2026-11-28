import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show ListView, NavigationBar, Scrollable, TextField;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/main.dart';

/// Drives the Dictionary tab against the real shipped dictionary, at the
/// 360dp width of the test phone, since that's where layout problems show up.
void main() {
  late Directory tmp;
  late DictionaryDatabase db;

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    tmp = Directory.systemTemp.createTempSync('kotoba_dict_ui');
    final file = File('${tmp.path}/dictionary.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), file);
    final sentences = File('${tmp.path}/sentences.sqlite');
    await DictionaryDatabase.inflate(File('assets/seed/sentences.sqlite.gz').openRead(), sentences);
    db = DictionaryDatabase.openFile(file.path, sentencesPath: sentences.path);
  });

  tearDownAll(() {
    db.close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> launch(
    WidgetTester tester, {
    DictionaryLoader? loader,
    double textScale = 1.0,
    AppDatabase? appDb,
    ContentDatabase? contentDb,
  }) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(
      KotobaApp(
        contentDb: contentDb ?? ContentDatabase.forTesting(NativeDatabase.memory()),
        appDb: appDb ?? AppDatabase.forTesting(NativeDatabase.memory()),
        dictionaryLoader: loader ?? () async => db,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Dictionary')));
    await tester.pumpAndSettle();
  }

  Future<void> search(WidgetTester tester, String q) async {
    await tester.enterText(find.byType(TextField), q);
    await tester.pump(const Duration(milliseconds: 300)); // past the debounce
    await tester.pumpAndSettle();
  }

  group('the tab', () {
    testWidgets('Home is first; the Dictionary opens on demand and Home survives the trip', (tester) async {
      var opened = 0;
      await launch(tester, loader: () async {
        opened++;
        return db;
      });
      expect(find.text('kotoba'), findsOneWidget);
      expect(opened, 0, reason: 'launching the app must not touch the dictionary');

      await openTab(tester);
      expect(opened, 1);
      expect(find.text('Look anything up'), findsOneWidget);

      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Home')));
      await tester.pumpAndSettle();
      expect(find.text('kotoba'), findsOneWidget);

      await openTab(tester);
      expect(opened, 1, reason: 'reopening the tab reuses the open database');
    });

    testWidgets('shows a loading state while the dictionary prepares', (tester) async {
      final completer = Completer<DictionaryDatabase>();
      await launch(tester, loader: () => completer.future);
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Dictionary')));
      await tester.pump();

      expect(find.text('Preparing the dictionary…'), findsOneWidget);

      completer.complete(db);
      await tester.pumpAndSettle();
      expect(find.text('Preparing the dictionary…'), findsNothing);
      expect(find.text('Look anything up'), findsOneWidget);
    });

    testWidgets('a failed open offers a retry that works', (tester) async {
      var attempts = 0;
      await launch(tester, loader: () async {
        if (++attempts == 1) throw StateError('disk full');
        return db;
      });
      await openTab(tester);

      expect(find.text("Couldn't open the dictionary"), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();

      expect(find.text("Couldn't open the dictionary"), findsNothing);
      expect(find.text('Look anything up'), findsOneWidget);
    });
  });

  group('searching', () {
    testWidgets('Japanese: a reading finds the word', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, 'たべる');

      expect(find.text('食べる'), findsWidgets);
      expect(find.text('Look anything up'), findsNothing);
    });

    testWidgets('English: a meaning finds the word, with its meaning shown', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, 'umbrella');

      expect(find.text('傘'), findsOneWidget);
      expect(find.textContaining('umbrella'), findsWidgets);
    });

    testWidgets('register shows up on a result (honorific 召し上がる)', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, '召し上がる');

      expect(find.text('Honorific'), findsWidgets);
    });

    testWidgets('no matches says so, and clearing returns to the prompt', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, 'zzzzqqqqxx');
      expect(find.text('No matches for "zzzzqqqqxx"'), findsOneWidget);

      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.text('Look anything up'), findsOneWidget);
    });
  });

  group('recent lookups', () {
    // Opens 食べる from search, goes back, and clears the box so the empty-state
    // (where Recent lives) shows.
    Future<void> lookUpAndReturn(WidgetTester tester) async {
      await search(tester, 'たべる');
      await tester.tap(find.text('食べる').first);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
    }

    testWidgets('a fresh install shows the prompt, not an empty history', (tester) async {
      await launch(tester);
      await openTab(tester);
      expect(find.text('RECENT'), findsNothing);
      expect(find.text('Look anything up'), findsOneWidget);
    });

    testWidgets('a word you opened is listed under Recent, with its reading and meaning', (tester) async {
      await launch(tester);
      await openTab(tester);
      await lookUpAndReturn(tester);

      expect(find.text('RECENT'), findsOneWidget);
      expect(find.text('食べる'), findsOneWidget);
      expect(find.text('たべる'), findsOneWidget);
      expect(find.text('to eat'), findsOneWidget);
      expect(find.text('Look anything up'), findsNothing);
    });

    testWidgets('looking the same word up twice lists it once', (tester) async {
      await launch(tester);
      await openTab(tester);
      await lookUpAndReturn(tester);
      await tester.tap(find.text('食べる'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('食べる'), findsOneWidget);
    });

    testWidgets('tapping a recent reopens its entry', (tester) async {
      await launch(tester);
      await openTab(tester);
      await lookUpAndReturn(tester);

      await tester.tap(find.text('食べる'));
      await tester.pumpAndSettle();

      expect(find.text('taberu'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Other ways to say it'), 300, scrollable: find.byType(Scrollable).last);
      expect(find.text('Other ways to say it'), findsOneWidget);
    });

    testWidgets('Clear empties the history and brings the prompt back', (tester) async {
      await launch(tester);
      await openTab(tester);
      await lookUpAndReturn(tester);

      await tester.tap(find.text('Clear'));
      await tester.pumpAndSettle();

      expect(find.text('RECENT'), findsNothing);
      expect(find.text('Look anything up'), findsOneWidget);
    });
  });

  group('an entry', () {
    Future<void> openEntry(WidgetTester tester, String q, String headword) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, q);
      await tester.tap(find.text(headword).first);
      await tester.pumpAndSettle();
    }

    testWidgets('shows how it is written, read (with romaji) and what it means', (tester) async {
      await openEntry(tester, 'たべる', '食べる');

      expect(find.text('食べる'), findsWidgets);
      expect(find.text('たべる'), findsWidgets);
      expect(find.text('taberu'), findsOneWidget);
      expect(find.text('to eat'), findsWidgets);
      expect(find.text('Common word'), findsOneWidget);
    });

    testWidgets('"other ways to say it" spans the registers, grouped under headings', (tester) async {
      await openEntry(tester, 'たべる', '食べる');
      await tester.scrollUntilVisible(find.text('Other ways to say it'), 300, scrollable: find.byType(Scrollable).last);

      expect(find.text('Other ways to say it'), findsOneWidget);
      for (final heading in ['HONORIFIC', 'HUMBLE', 'CASUAL']) {
        await tester.scrollUntilVisible(find.text(heading), 200, scrollable: find.byType(Scrollable).last);
        expect(find.text(heading), findsOneWidget, reason: heading);
      }
      await tester.scrollUntilVisible(find.textContaining('召し上がる', findRichText: true), 200, scrollable: find.byType(Scrollable).last);
      expect(find.textContaining('召し上がる', findRichText: true), findsOneWidget);
    });

    testWidgets('an alternative opens its own entry, and back returns', (tester) async {
      await openEntry(tester, 'たべる', '食べる');
      final alt = find.textContaining('召し上がる', findRichText: true);
      await tester.scrollUntilVisible(alt, 300, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(alt); // fully on screen, not clipped at the edge
      await tester.pumpAndSettle();
      await tester.tap(alt);
      await tester.pumpAndSettle();

      expect(find.text('めしあがる'), findsWidgets);
      expect(find.text('honorific'), findsWidgets, reason: 'its sense carries the honorific tag');

      await tester.pageBack();
      await tester.pumpAndSettle();
      // Back on 食べる, still scrolled to where we left it (not reset to the top).
      expect(find.text('Other ways to say it'), findsOneWidget);
      expect(find.textContaining('召し上がる', findRichText: true), findsOneWidget);
    });

    testWidgets('each kanji in the word opens its page', (tester) async {
      await openEntry(tester, 'たべる', '食べる');
      expect(find.text('KANJI IN THIS WORD'), findsOneWidget);

      await tester.tap(find.text('食').first);
      await tester.pumpAndSettle();

      expect(find.textContaining('eat'), findsWidgets);
      expect(find.textContaining('strokes'), findsOneWidget);
      expect(find.text('Words with 食'), findsOneWidget);
    });

    testWidgets('survives 2x text on a small screen without overflowing', (tester) async {
      await launch(tester, textScale: 2.0);
      await openTab(tester);
      await search(tester, 'たべる');
      await tester.tap(find.text('食べる').first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Other ways to say it'), 300, scrollable: find.byType(Scrollable).last);

      expect(tester.takeException(), isNull);
    });
  });

  group('example sentences and credits', () {
    Future<void> openSchool(WidgetTester tester, {double textScale = 1.0}) async {
      await launch(tester, textScale: textScale);
      await openTab(tester);
      await search(tester, 'がっこう');
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('学校')).first);
      await tester.pumpAndSettle();
    }

    testWidgets('an entry shows three examples with translations, and the rest on request', (tester) async {
      await openSchool(tester);
      final examples = find.text('Examples');
      await tester.scrollUntilVisible(examples, 300, scrollable: find.byType(Scrollable).last);
      expect(examples, findsOneWidget);

      final sentences = db.examples(db.search('学校').firstWhere((h) => h.headword == '学校').id);
      expect(sentences.length, greaterThan(3), reason: 'the test needs more than three to hide some');
      for (final e in sentences.take(3)) {
        await tester.scrollUntilVisible(find.text(e.english), 200, scrollable: find.byType(Scrollable).last);
        expect(find.text(e.english), findsOneWidget);
      }
      expect(find.text(sentences[3].english), findsNothing);

      final more = find.text('Show ${sentences.length - 3} more');
      await tester.scrollUntilVisible(more, 200, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(sentences[3].english), 200, scrollable: find.byType(Scrollable).last);
      expect(find.text(sentences[3].english), findsOneWidget);
    });

    testWidgets('every entry credits its sources and links to the full credits', (tester) async {
      await openSchool(tester);
      final link = find.text('Credits & licences');
      await tester.scrollUntilVisible(link, 400, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tatoeba (CC BY 2.0 FR)'), findsOneWidget);

      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('JMdict, KANJIDIC2 and KRADFILE'), findsOneWidget);
      expect(find.text('Tatoeba'), findsOneWidget);
    });

    testWidgets('the credits are reachable from the empty search screen too', (tester) async {
      await launch(tester);
      await openTab(tester);
      await tester.tap(find.text('Credits & licences'));
      await tester.pumpAndSettle();
      expect(find.textContaining('CC BY 2.0 FR'), findsWidgets);
    });

    testWidgets('examples and credits fit at 2x text on a small screen', (tester) async {
      await openSchool(tester, textScale: 2.0);
      final link = find.text('Credits & licences');
      await tester.scrollUntilVisible(link, 400, scrollable: find.byType(Scrollable).last);
      await tester.ensureVisible(link);
      await tester.pumpAndSettle();
      await tester.tap(link);
      await tester.pumpAndSettle();
      expect(find.text('JMdict, KANJIDIC2 and KRADFILE'), findsOneWidget, reason: 'the credits page opened');
      await tester.scrollUntilVisible(find.text('Tatoeba'), 300, scrollable: find.byType(Scrollable).last);
      expect(tester.takeException(), isNull);
    });
  });

  group('romaji search', () {
    testWidgets('typing taberu finds 食べる', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, 'taberu');

      expect(find.descendant(of: find.byType(ListView), matching: find.text('食べる')), findsWidgets);
    });
  });

  group('the study list', () {
    late AppDatabase appDb;
    late ContentDatabase contentDb;

    setUp(() {
      appDb = AppDatabase.forTesting(NativeDatabase.memory());
      contentDb = ContentDatabase.forTesting(NativeDatabase.memory());
    });

    Future<void> openEat(WidgetTester tester, {double textScale = 1.0}) async {
      await launch(tester, appDb: appDb, contentDb: contentDb, textScale: textScale);
      await openTab(tester);
      await search(tester, 'たべる');
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('食べる')).first);
      await tester.pumpAndSettle();
    }

    Future<List<UserWord>> words() => appDb.select(appDb.userWords).get();

    testWidgets('Add puts the word on the list, says so, and persists it', (tester) async {
      await openEat(tester);
      expect(find.text('Add to my study list'), findsOneWidget);
      expect(find.text('On your study list'), findsNothing);

      await tester.tap(find.text('Add to my study list'));
      await tester.pumpAndSettle();

      expect(find.text('On your study list'), findsOneWidget);
      expect(find.text('Add to my study list'), findsNothing);
      expect(find.textContaining('next session'), findsOneWidget, reason: 'the confirmation');
      final saved = await words();
      expect(saved.single.headword, '食べる');
      expect(saved.single.reading, 'たべる');
      expect(saved.single.meaning, startsWith('to eat'));
    });

    testWidgets('Undo in the confirmation takes it back off', (tester) async {
      await openEat(tester);
      await tester.tap(find.text('Add to my study list'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();

      expect(await words(), isEmpty);
      expect(find.text('Add to my study list'), findsOneWidget);
    });

    testWidgets('Remove takes it off, and reopening the entry shows the saved state', (tester) async {
      await openEat(tester);
      await tester.tap(find.text('Add to my study list'));
      await tester.pumpAndSettle();

      // Leave and come back: still on the list.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('食べる')).first);
      await tester.pumpAndSettle();
      expect(find.text('On your study list'), findsOneWidget);

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(await words(), isEmpty);
      expect(find.text('Add to my study list'), findsOneWidget);
    });

    testWidgets('a word you have already started studying cannot be removed', (tester) async {
      await openEat(tester);
      await tester.tap(find.text('Add to my study list'));
      await tester.pumpAndSettle();
      final word = (await words()).single;
      await appDb.into(appDb.reviewCards).insert(
            ReviewCardsCompanion.insert(contentType: 'user', contentId: word.id),
          );

      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();

      expect((await words()).length, 1);
      expect(find.text('On your study list'), findsOneWidget);
      expect(find.textContaining('already started'), findsOneWidget);
    });

    testWidgets('a word in the bundled deck says so instead of offering to add it', (tester) async {
      await contentDb.into(contentDb.vocab).insert(
            VocabCompanion.insert(
              kanjiForm: const Value('食べる'),
              reading: 'たべる',
              meaning: 'to eat',
              jlptLevel: 'N5',
            ),
          );
      await openEat(tester);

      expect(find.textContaining('Already in your N5/N4 deck'), findsOneWidget);
      expect(find.text('Add to my study list'), findsNothing);
    });

    testWidgets('fits at 2x text on a small screen', (tester) async {
      await openEat(tester, textScale: 2.0);
      expect(find.text('Add to my study list'), findsOneWidget);
      await tester.tap(find.text('Add to my study list'));
      await tester.pumpAndSettle();

      expect(find.text('On your study list'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('a kanji page', () {
    testWidgets('shows readings with romaji and tappable components', (tester) async {
      await launch(tester);
      await openTab(tester);
      await search(tester, '明日');
      // The query itself is in the search box (find.text matches it too), so
      // tap the result in the list, not the first match.
      await tester.tap(find.descendant(of: find.byType(ListView), matching: find.text('明日')).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('明').first);
      await tester.pumpAndSettle();

      expect(find.text('MADE OF'), findsOneWidget);
      expect(find.textContaining('メイ'), findsWidgets);
      expect(find.textContaining('mei'), findsWidgets);

      // 日 is a kanji in its own right, so its chip leads to its page.
      await tester.tap(find.text('日').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('sun'), findsWidgets);
    });
  });
}
