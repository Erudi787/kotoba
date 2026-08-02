import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/content_database.dart';
import 'package:kotoba/main.dart';

Future<(ContentDatabase, AppDatabase)> _seededDatabases() async {
  final content = ContentDatabase.forTesting(NativeDatabase.memory());
  final app = AppDatabase.forTesting(NativeDatabase.memory());

  await content.into(content.kanji).insert(
        KanjiCompanion.insert(
          character: '日',
          meanings: 'day, sun',
          onyomi: 'ニチ',
          kunyomi: 'ひ',
          jlptLevel: 'N5',
          components: '',
        ),
      );
  await content.into(content.vocab).insert(
        VocabCompanion.insert(
          kanjiForm: const Value('日'),
          reading: 'ひ',
          meaning: 'day',
          jlptLevel: 'N5',
        ),
      );

  return (content, app);
}

/// The seeded word's learn walkthrough is 2 steps (word, then its one
/// kanji) -- taps "Next" until "Start reviewing" appears, then taps that.
Future<void> _finishLearnFlow(WidgetTester tester) async {
  while (find.text('Start reviewing').evaluate().isEmpty) {
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
  }
  await tester.tap(find.text('Start reviewing'));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  testWidgets('new kanji-containing word starts on the learn walkthrough', (tester) async {
    final (content, app) = await _seededDatabases();
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();

    expect(find.text('New word'), findsOneWidget);
    expect(find.text('日'), findsWidgets);

    await _finishLearnFlow(tester);

    expect(find.text('Show answer'), findsOneWidget);
  });

  testWidgets('revealing a card shows rating buttons, rating advances the queue', (tester) async {
    final (content, app) = await _seededDatabases();
    await tester.pumpWidget(KotobaApp(contentDb: content, appDb: app));
    await tester.pumpAndSettle();

    await _finishLearnFlow(tester);

    expect(find.text('Again'), findsNothing);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();

    expect(find.text('Again'), findsOneWidget);
    expect(find.text('Good'), findsOneWidget);

    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    // The seeded vocab word (日) and its standalone kanji card (日) are two
    // distinct deck items -- rating the first lands on the second.
    expect(find.text('Show answer'), findsOneWidget);
    await tester.tap(find.text('Show answer'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Good'));
    await tester.pumpAndSettle();

    expect(find.text('Session done'), findsOneWidget);

    final cards = await app.select(app.reviewCards).get();
    expect(cards, hasLength(2));
    expect(cards.every((c) => c.reps == 1), isTrue);
  });
}
