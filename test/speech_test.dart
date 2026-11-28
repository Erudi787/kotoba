import 'dart:ui' show Size;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart' show MaterialApp, Scaffold;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/core/speech.dart';
import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/main.dart';

class FakeSpeech implements Speech {
  bool voice;
  final spoken = <String>[];
  FakeSpeech({this.voice = true});

  @override
  Future<bool> available() async => voice;

  @override
  Future<void> speak(String text) async => spoken.add(text);
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late FakeSpeech fake;
  late Speech real;

  setUp(() {
    real = speech;
    fake = FakeSpeech();
    speech = fake;
  });

  tearDown(() => speech = real);

  Future<void> pumpButton(WidgetTester tester, String text) => tester.pumpWidget(
        MaterialApp(home: Scaffold(body: SpeakButton(text: text))),
      );

  testWidgets('says the text when there is a Japanese voice', (tester) async {
    await pumpButton(tester, 'たべる');
    await tester.tap(find.byTooltip('Say it'));
    await tester.pumpAndSettle();
    expect(fake.spoken, ['たべる']);
  });

  testWidgets('without a Japanese voice it says how to add one', (tester) async {
    fake.voice = false;
    await pumpButton(tester, 'たべる');
    await tester.tap(find.byTooltip('Say it'));
    await tester.pumpAndSettle();
    expect(fake.spoken, isEmpty);
    expect(find.text(SpeakButton.noVoiceMessage), findsOneWidget);
  });

  testWidgets('a broken voice engine never breaks the screen', (tester) async {
    speech = _ThrowingSpeech();
    await pumpButton(tester, 'たべる');
    await tester.tap(find.byTooltip('Say it'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('review: a word card can be heard; a kanji card has no speaker', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final content = ContentDatabase.forTesting(NativeDatabase.memory());
    final app = AppDatabase.forTesting(NativeDatabase.memory());
    await content.into(content.kanji).insert(KanjiCompanion.insert(
          character: '日', meanings: 'day, sun', onyomi: 'ニチ', kunyomi: 'ひ', jlptLevel: 'N5', components: ''));
    await content.into(content.vocab).insert(VocabCompanion.insert(
          kanjiForm: const Value('日'), reading: 'ひ', meaning: 'day', jlptLevel: 'N5'));

    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Start today's session"));
    await tester.pumpAndSettle();

    // Learn walkthrough, word step: the speaker is there.
    await tester.tap(find.byTooltip('Say it'));
    await tester.pumpAndSettle();
    expect(fake.spoken, ['ひ']);

    // Kanji step: no speaker for the on/kun list.
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Say it'), findsNothing);
    await tester.tap(find.text('Start reviewing'));
    await tester.pumpAndSettle();

    // The word card, once revealed.
    expect(find.byTooltip('Say it'), findsNothing, reason: 'hidden until the answer shows');
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Say it'));
    await tester.pumpAndSettle();
    expect(fake.spoken, ['ひ', 'ひ']);
  });
}

class _ThrowingSpeech implements Speech {
  @override
  Future<bool> available() async => throw Exception('engine crashed');

  @override
  Future<void> speak(String text) async => throw Exception('engine crashed');
}
