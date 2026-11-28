import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show Brightness, Scrollable, Theme, ThemeMode;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/prefs.dart';
import 'package:kotoba/data/settings_store.dart';
import 'package:kotoba/features/review/review_screen.dart';
import 'package:kotoba/main.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase app;
  late ContentDatabase content;

  setUp(() async {
    app = AppDatabase.forTesting(NativeDatabase.memory());
    content = ContentDatabase.forTesting(NativeDatabase.memory());
    await content.into(content.kanji).insert(KanjiCompanion.insert(
          character: '日', meanings: 'day, sun', onyomi: 'ニチ', kunyomi: 'ひ', jlptLevel: 'N5', components: ''));
    for (var i = 0; i < 12; i++) {
      await content.into(content.vocab).insert(VocabCompanion.insert(
            kanjiForm: Value('日$i'), reading: 'ひ$i', meaning: 'day $i', jlptLevel: 'N5', frequencyRank: Value(i + 1)));
    }
  });

  group('Prefs', () {
    test('defaults: 15 cards, 5 minutes, theme like the phone, romaji on', () async {
      final p = Prefs(app);
      await p.load();
      expect(p.sessionSize, 15);
      expect(p.sessionTimeCap, const Duration(minutes: 5));
      expect(p.theme, ThemeMode.system);
      expect(p.romaji, isTrue);
    });

    test('changes are saved and come back on the next load', () async {
      final p = Prefs(app);
      await p.setSessionSize(5);
      await p.setSessionMinutes(0);
      await p.setTheme(ThemeMode.dark);
      await p.setRomaji(false);

      final again = Prefs(app);
      await again.load();
      expect(again.sessionSize, 5);
      expect(again.sessionTimeCap, isNull, reason: '0 minutes means no limit');
      expect(again.theme, ThemeMode.dark);
      expect(again.romaji, isFalse);
    });

    test('nonsense in the settings table is ignored, not trusted', () async {
      final store = SettingsStore(app);
      await store.set('prefs.sessionSize', '9999');
      await store.set('prefs.sessionMinutes', 'soon');
      await store.set('prefs.theme', 'purple');
      final p = Prefs(app);
      await p.load();
      expect(p.sessionSize, 15);
      expect(p.sessionMinutes, 5);
      expect(p.theme, ThemeMode.system);
    });

    test('a change notifies listeners straight away', () async {
      final p = Prefs(app);
      var calls = 0;
      p.addListener(() => calls++);
      await p.setRomaji(false);
      expect(calls, 1);
    });
  });

  group('in the app', () {
    Future<void> launch(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
      await tester.pumpAndSettle();
    }

    Future<void> openSettings(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
    }

    Future<void> tapChoice(WidgetTester tester, String label) async {
      await tester.scrollUntilVisible(find.text(label), 100, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    testWidgets('Dark switches the whole app to the dark theme', (tester) async {
      await launch(tester);
      expect(Theme.of(tester.element(find.text('kotoba'))).brightness, Brightness.light);
      await openSettings(tester);
      await tapChoice(tester, 'Dark');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(Theme.of(tester.element(find.text('kotoba'))).brightness, Brightness.dark);
    });

    testWidgets('cards per session changes what Home offers and what a session holds', (tester) async {
      await launch(tester);
      expect(find.textContaining('13 new'), findsOneWidget, reason: '12 words + 1 kanji, all fit in 15');
      await openSettings(tester);
      await tapChoice(tester, '5');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.textContaining('5 new'), findsOneWidget);

      await tester.tap(find.text("Start today's session"));
      await tester.pumpAndSettle();
      final review = tester.widget<ReviewScreen>(find.byType(ReviewScreen));
      expect(review.sessionCap, 5);
      expect(review.sessionTimeCap, const Duration(minutes: 5));
    });

    testWidgets('No limit removes the session time cap', (tester) async {
      await launch(tester);
      await openSettings(tester);
      await tapChoice(tester, 'No limit');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text("Start today's session"));
      await tester.pumpAndSettle();
      expect(tester.widget<ReviewScreen>(find.byType(ReviewScreen)).sessionTimeCap, isNull);
    });

    testWidgets('turning romaji off hides it under readings', (tester) async {
      await launch(tester);
      await tester.tap(find.text("Start today's session"));
      await tester.pumpAndSettle();
      expect(find.text('hi0'), findsOneWidget, reason: 'romaji under ひ0 by default');

      // Leave the session, switch romaji off, come back.
      await tester.tap(find.byTooltip('Back to Home'));
      await tester.pumpAndSettle();
      await openSettings(tester);
      await tapChoice(tester, 'Show romaji');
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text("Start today's session"));
      await tester.pumpAndSettle();
      expect(find.text('ひ0'), findsOneWidget);
      expect(find.text('hi0'), findsNothing);
    });

    testWidgets('settings fit at 2x text on a small screen', (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await launch(tester);
      await openSettings(tester);
      await tester.scrollUntilVisible(find.text('Credits & licences'), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  });
}
