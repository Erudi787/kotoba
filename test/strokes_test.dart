import 'dart:io';
import 'dart:ui' show Offset, Rect, Size;

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp, MediaQuery, MediaQueryData, Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as raw;

import 'package:kotoba/core/svg_path.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/data/dictionary_activity.dart';
import 'package:kotoba/data/dictionary_database.dart';
import 'package:kotoba/features/dictionary/kanji_screen.dart';
import 'package:kotoba/features/dictionary/stroke_order.dart';

void main() {
  group('parseSvgPath', () {
    Rect bounds(String d) => parseSvgPath(d).$1.getBounds();

    test('absolute moveto + cubic, and the start point', () {
      final (path, start) = parseSvgPath('M10,20C10,30 20,40 30,40');
      expect(start, const Offset(10, 20));
      expect(path.getBounds().right, closeTo(30, 0.01));
      expect(path.getBounds().bottom, closeTo(40, 0.01));
    });

    test('relative cubic with implicit repeats and run-together numbers', () {
      // Two relative curves after one "c"; "-0.12" and ".5.5" style numbers.
      final b = bounds('M0,0c5,0 10,5 10,10 0,5-5,10-10,10');
      expect(b.left, closeTo(0, 0.01));
      expect(b.right, closeTo(10, 0.01));
      expect(b.bottom, closeTo(20, 0.01));
      expect(bounds('M1,1l.5.5').right, closeTo(1.5, 0.01));
    });

    test('smooth curve reflects the previous control point', () {
      // A symmetric S-bend: the s segment mirrors the c segment.
      final b = bounds('M0,0c0,10 10,10 10,0s10,-10 10,0');
      expect(b.right, closeTo(20, 0.01));
      expect(b.top, lessThan(-5), reason: 'the reflected half bends the other way');
      expect(b.bottom, greaterThan(5));
    });

    test('lines, h/v and closepath', () {
      final b = bounds('M0,0H10V10h-10z');
      expect((b.width, b.height), (10.0, 10.0));
    });

    test('garbage is a FormatException, not a crash elsewhere', () {
      expect(() => parseSvgPath('10,10'), throwsFormatException);
      expect(() => parseSvgPath('M0,0A1,1 0 0 1 5,5'), throwsFormatException);
    });
  });

  group('the shipped stroke data', () {
    late Directory tmp;
    late File file;

    setUpAll(() async {
      tmp = Directory.systemTemp.createTempSync('kotoba_strokes');
      file = File('${tmp.path}/strokes.sqlite');
      await DictionaryDatabase.inflate(File('assets/seed/strokes.sqlite.gz').openRead(), file);
    });

    tearDownAll(() => tmp.deleteSync(recursive: true));

    test('carries the expected schema version', () {
      expect(DictionaryDatabase.isCurrentVersion(file.path, expected: strokesSchemaVersion), isTrue);
    });

    test('every stroke of every character parses and stays on the 109x109 grid', () {
      final db = raw.sqlite3.open(file.path, mode: raw.OpenMode.readOnly);
      addTearDown(db.dispose);
      var characters = 0, strokes = 0;
      for (final r in db.select('SELECT ch, paths FROM stroke')) {
        characters++;
        for (final d in (r['paths'] as String).split('\n')) {
          strokes++;
          final b = parseSvgPath(d).$1.getBounds();
          expect(b.left >= -5 && b.top >= -5 && b.right <= 114 && b.bottom <= 114, isTrue, reason: '${r['ch']}: $d');
        }
      }
      expect(characters, greaterThan(6000));
      expect(strokes, greaterThan(60000));
    });
  });

  group('on the kanji page', () {
    late Directory tmp;
    late DictionaryDatabase withStrokes;
    late DictionaryDatabase without;

    setUpAll(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      tmp = Directory.systemTemp.createTempSync('kotoba_strokes_ui');
      final dict = File('${tmp.path}/dictionary.sqlite');
      final strokes = File('${tmp.path}/strokes.sqlite');
      await DictionaryDatabase.inflate(File('assets/seed/dictionary.sqlite.gz').openRead(), dict);
      await DictionaryDatabase.inflate(File('assets/seed/strokes.sqlite.gz').openRead(), strokes);
      withStrokes = DictionaryDatabase.openFile(dict.path, strokesPath: strokes.path);
      without = DictionaryDatabase.openFile(dict.path);
    });

    tearDownAll(() {
      withStrokes.close();
      without.close();
      tmp.deleteSync(recursive: true);
    });

    test('strokes come back in order; none without the file or for a non-kanji', () {
      expect(withStrokes.hasStrokes, isTrue);
      expect(withStrokes.strokes('学'), hasLength(8));
      expect(withStrokes.strokes('食'), hasLength(9));
      expect(withStrokes.strokes('A'), isEmpty);
      expect(without.strokes('学'), isEmpty);
    });

    Future<void> show(WidgetTester tester, DictionaryDatabase db, {bool reduceMotion = false, double textScale = 1}) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(() {
        tester.view.reset();
        tester.platformDispatcher.clearAllTestValues();
      });
      final activity = DictionaryActivity(
        app: AppDatabase.forTesting(NativeDatabase.memory()),
        content: ContentDatabase.forTesting(NativeDatabase.memory()),
      );
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion, size: const Size(360, 800)),
          child: KanjiScreen(db: db, activity: activity, character: '学'),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('shows the stroke order, which animates and can be replayed', (tester) async {
      await show(tester, withStrokes);
      await tester.scrollUntilVisible(find.byType(StrokeOrderView), 150, scrollable: find.byType(Scrollable).first);
      expect(find.text('STROKE ORDER'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Stroke order, 8 strokes')), findsOneWidget);

      await tester.tap(find.byType(StrokeOrderView));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isTrue, reason: 'replaying');
      await tester.pumpAndSettle();
    });

    testWidgets('with animations turned off it shows the finished diagram straight away', (tester) async {
      await show(tester, withStrokes, reduceMotion: true);
      await tester.scrollUntilVisible(find.byType(StrokeOrderView), 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle(); // let the scroll itself come to rest
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tap(find.byType(StrokeOrderView));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('no stroke data: no section', (tester) async {
      await show(tester, without);
      expect(find.text('STROKE ORDER'), findsNothing);
    });

    testWidgets('fits at 2x text on a small screen', (tester) async {
      await show(tester, withStrokes, textScale: 2);
      await tester.scrollUntilVisible(find.byType(StrokeOrderView), 150, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);
    });
  });
}
