import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/data/app_database.dart';
import 'package:kotoba/data/quiz_hints.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase app;
  late QuizHints hints;
  final t0 = DateTime(2026, 3, 1, 9);
  DateTime at(int minutes) => t0.add(Duration(minutes: minutes));

  setUp(() {
    app = AppDatabase.forTesting(NativeDatabase.memory());
    hints = QuizHints(app);
  });

  tearDown(() => app.close());

  test('you start with 3, full', () async {
    final s = await hints.status(now: t0);
    expect(s.available, 3);
    expect(s.full, isTrue);
    expect(s.nextAt, isNull);
  });

  test('spending counts down to zero, then there are none to spend', () async {
    expect((await hints.spend(now: t0))!.available, 2);
    expect((await hints.spend(now: t0))!.available, 1);
    expect((await hints.spend(now: t0))!.available, 0);
    expect(await hints.spend(now: t0), isNull);
    expect((await hints.status(now: t0)).available, 0);
  });

  test('one comes back every 15 minutes, counted from the first spend', () async {
    await hints.spend(now: t0);
    await hints.spend(now: at(5));
    await hints.spend(now: at(10));

    var s = await hints.status(now: at(14));
    expect(s.available, 0);
    expect(s.nextAt, at(15), reason: 'spending more later does not delay the next one');

    s = await hints.status(now: at(15));
    expect(s.available, 1);
    expect(s.nextAt, at(30));

    expect((await hints.status(now: at(44))).available, 2);
    final full = await hints.status(now: at(45));
    expect(full.available, 3);
    expect(full.full, isTrue);
  });

  test('never more than 3, however long you are away', () async {
    await hints.spend(now: t0);
    expect((await hints.status(now: t0.add(const Duration(days: 30)))).available, 3);
  });

  test('spending after a partial refill keeps the running clock', () async {
    await hints.spend(now: t0); // 2, next at 15
    await hints.spend(now: t0); // 1, next at 15
    await hints.spend(now: at(20)); // refilled to 2 at 15, spend -> 1; next at 30
    final s = await hints.status(now: at(21));
    expect(s.available, 1);
    expect(s.nextAt, at(30));
  });

  test('spending from full starts the clock at that moment', () async {
    await hints.spend(now: at(100));
    expect((await hints.status(now: at(101))).nextAt, at(115));
  });

  test('survives a restart (it is in the database)', () async {
    await hints.spend(now: t0);
    await hints.spend(now: t0);
    expect((await QuizHints(app).status(now: at(1))).available, 1);
  });

  test('a clock set backwards neither refills nor takes hints away', () async {
    await hints.spend(now: t0);
    final s = await hints.status(now: t0.subtract(const Duration(hours: 2)));
    expect(s.available, 2);
  });
}
