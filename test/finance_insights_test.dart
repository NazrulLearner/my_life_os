import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/budget.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/finance_insights.dart';
import 'package:my_life_os/features/finance/domain/finance_report.dart';
import 'package:my_life_os/features/finance/domain/finance_transaction.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';
import 'package:my_life_os/features/finance/domain/savings_plan.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';

FinanceReport report({
  int income = 0,
  int expense = 0,
  List<CategoryExpense> expenses = const [],
}) =>
    FinanceReport(
      incomeMinor: income,
      expenseMinor: expense,
      transactionCount: 0,
      expenseByCategory: expenses,
      monthlyCashFlow: const [],
    );

FinanceTransaction tx(int id, DateTime date) => FinanceTransaction(
      id: id,
      type: TransactionType.expense,
      amountMinor: 100,
      occurredOn: date,
      accountId: 1,
      accountName: 'Cash',
      categoryId: 1,
    );

Budget budget(String name, int amount, int spent) => Budget(
      id: name.hashCode,
      categoryId: name.hashCode,
      categoryName: name,
      categoryArchived: false,
      month: BudgetMonth(2026, 11),
      amountMinor: amount,
      spentMinor: spent,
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

  group('build', () {
    test('no data gives no insights', () {
      expect(FinanceInsights.build(report: report()), isEmpty);
    });

    test('top expense and saving rate', () {
      final lines = FinanceInsights.build(
        report: report(
          income: 100000,
          expense: 40000,
          expenses: const [
            CategoryExpense(categoryName: 'Food', amountMinor: 30000),
            CategoryExpense(categoryName: 'Bills', amountMinor: 10000),
          ],
        ),
      );
      expect(lines.first.text, contains('Food'));
      expect(lines.first.text, contains('75%'));
      expect(lines.any((l) => l.text.contains('kept 60%')), isTrue);
    });

    test('spending above income is a warning', () {
      final lines = FinanceInsights.build(
        report: report(income: 1000, expense: 3000),
      );
      expect(
        lines.any((l) => l.tone == InsightTone.warning && l.text.contains('above income')),
        isTrue,
      );
    });

    test('budget over and on track', () {
      BudgetSummary summary(List<Budget> items) => BudgetSummary(
            month: BudgetMonth(2026, 11),
            phase: BudgetMonthPhase.current,
            budgets: items,
            unbudgetedSpentMinor: 0,
          );
      final over = FinanceInsights.build(
        report: report(income: 1, expense: 1),
        budget: summary([budget('Food', 1000, 1500), budget('Bills', 1000, 100)]),
      );
      expect(over.any((l) => l.text == 'Over budget: Food.'), isTrue);
      final fine = FinanceInsights.build(
        report: report(income: 1, expense: 1),
        budget: summary([budget('Food', 1000, 100)]),
      );
      expect(fine.any((l) => l.tone == InsightTone.good && l.text.contains('on track')), isTrue);
    });

    test('savings: overdue warning and daily target', () {
      final summary = SavingsSummary.from(const [
        SavingsGoal(id: 1, name: 'Late', targetMinor: 5000, savedMinor: 0, targetDate: '2026-11-01'),
        SavingsGoal(id: 2, name: 'Soon', targetMinor: 10000, savedMinor: 0, targetDate: '2026-11-27'),
      ], '2026-11-17');
      final lines = FinanceInsights.build(
        report: report(income: 1, expense: 1),
        savings: summary,
      );
      expect(lines.any((l) => l.text.contains('past its deadline')), isTrue);
      expect(lines.any((l) => l.text.contains('a day')), isTrue);
    });

    test('last month comparison only when last month had spending', () {
      final none = FinanceInsights.build(
        report: report(income: 1, expense: 1),
        previousReport: report(),
      );
      expect(none.any((l) => l.text.contains('Last month')), isFalse);
      final some = FinanceInsights.build(
        report: report(income: 1, expense: 1),
        previousReport: report(expense: 5000),
      );
      expect(some.any((l) => l.text.contains('Last month')), isTrue);
    });
  });
}
