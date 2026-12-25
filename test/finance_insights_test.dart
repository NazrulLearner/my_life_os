import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/finance_insights.dart';
import 'package:my_life_os/features/finance/domain/finance_transaction.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';

FinanceTransaction tx(int id, DateTime date) => FinanceTransaction(
  id: id,
  type: TransactionType.expense,
  amountMinor: 100,
  occurredOn: date,
  accountId: 1,
  accountName: 'Cash',
  categoryId: 1,
);

void main() {
  group('rates', () {
    test('saving rate', () {
      expect(FinanceInsights.savingRatePercent(620000, 215000), 65);
      expect(FinanceInsights.savingRatePercent(0, 100), isNull);
      expect(FinanceInsights.savingRatePercent(1000, 1500), -50);
    });

    test('share percent is safe with no total', () {
      expect(FinanceInsights.sharePercent(500000, 620000), 80);
      expect(FinanceInsights.sharePercent(5, 0), 0);
    });
  });

  group('recent', () {
    test('skips future transactions and counts them', () {
      final list = [
        tx(1, DateTime(2026, 11, 25)),
        tx(2, DateTime(2026, 11, 17)),
        tx(3, DateTime(2026, 11, 16)),
        tx(4, DateTime(2026, 11, 1)),
      ];
      final r = FinanceInsights.recent(list, '2026-11-17', limit: 2);
      expect(r.upcomingCount, 1);
      expect(r.recent.map((t) => t.id), [2, 3]);
    });
  });
}
