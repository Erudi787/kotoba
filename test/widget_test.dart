import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/main.dart';

void main() {
  testWidgets('app boots to review screen', (WidgetTester tester) async {
    await tester.pumpWidget(const KotobaApp());
    expect(find.text('review loop — Phase 1'), findsOneWidget);
  });
}
