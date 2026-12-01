import 'dart:ui' show Size;

import 'package:flutter/material.dart' show MaterialApp, Scaffold, Scrollable;
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart' show RecentLookup;
import 'package:kotoba/data/dictionary_models.dart';
import 'package:kotoba/features/dictionary/discover_view.dart';

/// The Dictionary's landing page on its own, with fixed data (the real-data
/// version is in dictionary_screen_test.dart).
void main() {
  const word = SearchHit(id: 1, headword: '運動', reading: 'うんどう', common: true, preview: 'exercise; movement; motion', tags: []);
  const phrase = SearchHit(id: 2, headword: 'お疲れ様です', reading: 'おつかれさまです', common: true,
      preview: "thank you (for your hard work); good work; that's enough for today", tags: []);
  const sentence = DailySentence(
    sentence: ExampleSentence(id: 3, japanese: 'もっと果物を食べるべきです。', english: 'You should eat more fruit.', surface: '食べる'),
    entryId: 4,
    headword: '食べる',
  );
  const kanji = KanjiDetail(
    character: '食',
    meanings: 'eat, food',
    onyomi: 'ショク, ジキ',
    kunyomi: 'く.う, く.らう, た.べる, は.む',
    grade: 2,
    strokes: 9,
    frequency: 328,
    components: [],
  );
  final recents = [
    RecentLookup(entryId: 9, headword: '食べるラー油', reading: 'たべるラーゆ', meaning: 'chili oil mixed with chopped garlic', lookedUpAt: DateTime(2026, 12, 1)),
  ];

  Future<List<String>> show(
    WidgetTester tester, {
    DailyPicks picks = const DailyPicks(word: word, phrase: phrase, sentence: sentence, kanji: kanji),
    double textScale = 1.0,
    List<RecentLookup>? recentList,
  }) async {
    final opened = <String>[];
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearAllTestValues();
    });
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: DiscoverView(
          picks: picks,
          recents: recentList ?? recents,
          onOpenEntry: (id) => opened.add('entry:$id'),
          onOpenKanji: (c) => opened.add('kanji:$c'),
          onShuffle: () => opened.add('shuffle'),
          onClearRecents: () => opened.add('clear'),
          onCredits: () => opened.add('credits'),
          onBrowse: (c) => opened.add('browse:${c.name}'),
          onBrowseKanji: () => opened.add('browse:kanji'),
          onBrowseSentences: () => opened.add('browse:sentences'),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return opened;
  }

  testWidgets('shows a word, a phrase, a sentence and a kanji, then recents', (tester) async {
    await show(tester);
    for (final t in ['TODAY', 'WORD', '運動', 'PHRASE', 'お疲れ様です', 'SENTENCE', 'You should eat more fruit.', 'KANJI', '食']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await tester.scrollUntilVisible(find.text('RECENT'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('食べるラー油'), findsOneWidget);
  });

  testWidgets('each card opens its entry or kanji page; Show me others asks for a new set', (tester) async {
    final opened = await show(tester);
    await tester.tap(find.text('運動'));
    await tester.tap(find.text('お疲れ様です'));
    await tester.tap(find.text('You should eat more fruit.'));
    await tester.tap(find.text('Show me others'));
    await tester.scrollUntilVisible(find.text('KANJI'), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('食'));
    expect(opened, ['entry:1', 'entry:2', 'entry:4', 'shuffle', 'kanji:食']);
  });

  testWidgets('Browse offers every category, kanji and sentences', (tester) async {
    final opened = await show(tester);
    await tester.scrollUntilVisible(find.text('BROWSE'), 200, scrollable: find.byType(Scrollable).first);
    for (final c in BrowseCategory.values) {
      expect(find.text(c.label), findsOneWidget, reason: c.label);
    }
    for (final chip in ['Verbs', 'Kanji by grade', 'Sentences']) {
      await tester.ensureVisible(find.text(chip));
      await tester.pumpAndSettle();
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
    }
    expect(opened, ['browse:verbs', 'browse:kanji', 'browse:sentences']);
  });

  testWidgets('nothing picked and nothing recent: browse and credits, no empty headings', (tester) async {
    await show(tester, picks: const DailyPicks(), recentList: const []);
    expect(find.text('TODAY'), findsNothing);
    expect(find.text('RECENT'), findsNothing);
    expect(find.text('Credits & licences'), findsOneWidget);
  });

  for (final section in ['header', 'word', 'phrase', 'sentence', 'kanji', 'recents']) {
    testWidgets('fits at 2x text on a small screen: $section', (tester) async {
      final picks = switch (section) {
        'word' => const DailyPicks(word: word),
        'phrase' => const DailyPicks(phrase: phrase),
        'sentence' => const DailyPicks(sentence: sentence),
        'kanji' => const DailyPicks(kanji: kanji),
        _ => const DailyPicks(word: word),
      };
      await show(tester, picks: picks, textScale: 2.0, recentList: section == 'recents' ? recents : const []);
      expect(tester.takeException(), isNull);
    });
  }
}
