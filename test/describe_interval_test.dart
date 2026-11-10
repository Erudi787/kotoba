import 'package:flutter_test/flutter_test.dart';

import 'package:kotoba/features/review/review_screen.dart';

void main() {
  group('describeInterval', () {
    test('one day (the minimum interval) reads as tomorrow', () {
      expect(describeInterval(const Duration(days: 1)), 'tomorrow');
    });

    test('under two weeks is counted in days', () {
      expect(describeInterval(const Duration(days: 3)), 'in 3 days');
      expect(describeInterval(const Duration(days: 13)), 'in 13 days');
    });

    test('weeks, then months, then years', () {
      expect(describeInterval(const Duration(days: 14)), 'in 2 weeks');
      expect(describeInterval(const Duration(days: 45)), 'in 6 weeks');
      expect(describeInterval(const Duration(days: 90)), 'in 3 months');
      expect(describeInterval(const Duration(days: 365)), 'in 1 year');
      expect(describeInterval(const Duration(days: 800)), 'in 2 years');
    });

    test('never says "in 1 days"', () {
      for (var d = 1; d <= 40; d++) {
        expect(describeInterval(Duration(days: d)), isNot(contains('in 1 days')));
      }
    });
  });
}
