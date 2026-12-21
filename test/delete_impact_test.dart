import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/delete_impact.dart';

void main() {
  group('DeleteImpact', () {
    test('no linked data means no warning lines', () {
      const impact = DeleteImpact();
      expect(impact.hasLinkedData, isFalse);
      expect(impact.totalLinked, 0);
      expect(impact.lines, isEmpty);
    });

    test('singular counts use singular words', () {
      const impact = DeleteImpact(transactions: 1);
      expect(impact.lines, ['This will also delete 1 transaction.']);
    });

    test('account cascade counts transactions and savings records', () {
      const impact = DeleteImpact(transactions: 12, allocations: 3);
      expect(impact.totalLinked, 15);
      expect(impact.lines, [
        'This will also delete 12 transactions and 3 savings records.',
      ]);
    });

    test('category cascade counts transactions and budgets', () {
      const impact = DeleteImpact(transactions: 2, budgets: 1);
      expect(impact.lines, [
        'This will also delete 2 transactions and 1 budget.',
      ]);
    });

    test('account cascade counts remittances too', () {
      const impact = DeleteImpact(
        transactions: 12,
        allocations: 3,
        remittances: 2,
      );
      expect(impact.totalLinked, 17);
      expect(impact.lines, [
        'This will also delete 12 transactions, 3 savings records '
            'and 2 remittances.',
      ]);
    });

    test('account/category cascade counts recurring rules too', () {
      const impact = DeleteImpact(transactions: 4, recurringRules: 2);
      expect(impact.totalLinked, 6);
      expect(impact.lines, [
        'This will also delete 4 transactions and 2 recurring rules.',
      ]);
      const one = DeleteImpact(recurringRules: 1);
      expect(one.lines, ['This will also delete 1 recurring rule.']);
    });

    test('all three kinds join with commas and "and"', () {
      const impact = DeleteImpact(transactions: 1, budgets: 2, allocations: 1);
      expect(impact.lines, [
        'This will also delete 1 transaction, 2 budgets '
            'and 1 savings record.',
      ]);
    });
  });
}
