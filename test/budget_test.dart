import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/budget.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';

Budget _budget(int amount, int spent, {String name = 'Food', bool archived = false}) {
  return Budget(
    id: 1,
    categoryId: 1,
    categoryName: name,
    categoryArchived: archived,
    month: BudgetMonth(2026, 11),
    amountMinor: amount,
    spentMinor: spent,
  );
}

void main() {
  group('Budget', () {
    test('remaining, percent and progress', () {
      final budget = _budget(150000, 60000);
      expect(budget.remainingMinor, 90000);
      expect(budget.percentUsed, 40);
      expect(budget.progress, closeTo(0.4, 1e-9));
      expect(budget.isOver, isFalse);
      expect(budget.overMinor, 0);
    });

    test('exactly on budget is not over', () {
      final budget = _budget(1000, 1000);
      expect(budget.isOver, isFalse);
      expect(budget.remainingMinor, 0);
      expect(budget.percentUsed, 100);
    });

    test('over budget: over amount is shown, the bar stays full', () {
      final budget = _budget(1000, 1550);
      expect(budget.isOver, isTrue);
      expect(budget.overMinor, 550);
      expect(budget.remainingMinor, -550);
      expect(budget.percentUsed, 155);
      expect(budget.progress, 1.0);
    });

    test('nothing spent', () {
      final budget = _budget(1000, 0);
      expect(budget.progress, 0.0);
      expect(budget.percentUsed, 0);
    });

    test('percent uses whole numbers without floating point drift', () {
      expect(_budget(300, 100).percentUsed, 33);
      expect(_budget(300, 200).percentUsed, 66);
    });
  });

  group('BudgetSummary', () {
    BudgetSummary summary(List<Budget> budgets, {int unbudgeted = 0}) {
      return BudgetSummary(
        month: BudgetMonth(2026, 11),
        phase: BudgetMonthPhase.current,
        budgets: budgets,
        unbudgetedSpentMinor: unbudgeted,
      );
    }

    test('adds up the budgeted categories only', () {
      final data = summary(
        [_budget(100000, 40000), _budget(50000, 60000, name: 'Transport')],
        unbudgeted: 7000,
      );
      expect(data.totalBudgetMinor, 150000);
      expect(data.totalSpentMinor, 100000);
      expect(data.remainingMinor, 50000);
      expect(data.isOver, isFalse);
      expect(data.unbudgetedSpentMinor, 7000);
    });

    test('is over when the budgeted total is exceeded', () {
      final data = summary([_budget(1000, 1500)]);
      expect(data.isOver, isTrue);
      expect(data.remainingMinor, -500);
      expect(data.progress, 1.0);
    });

    test('an empty month has zero totals and zero progress', () {
      final data = summary([]);
      expect(data.totalBudgetMinor, 0);
      expect(data.progress, 0.0);
      expect(data.isOver, isFalse);
    });
  });

  group('CopyBudgetsResult.describe', () {
    String text(int source, int copied, int existing, int archived) {
      return CopyBudgetsResult(
        sourceCount: source,
        copied: copied,
        skippedExisting: existing,
        skippedArchived: archived,
      ).describe('October 2026');
    }

    test('nothing to copy', () {
      expect(text(0, 0, 0, 0), 'There are no budgets in October 2026 to copy.');
    });

    test('everything copied', () {
      expect(text(3, 3, 0, 0), 'Copied 3 budgets from October 2026.');
      expect(text(1, 1, 0, 0), 'Copied 1 budget from October 2026.');
    });

    test('skips are explained and nothing is overwritten', () {
      final message = text(4, 2, 1, 1);
      expect(message, contains('Copied 2 budgets from October 2026.'));
      expect(message, contains('Skipped 1 that already exists'));
      expect(message, contains('nothing was overwritten'));
      expect(message, contains('Skipped 1 for archived category.'));
    });

    test('all skipped', () {
      final message = text(2, 0, 2, 0);
      expect(message, startsWith('Nothing was copied from October 2026.'));
      expect(message, contains('Skipped 2 that already exist'));
    });

    test('plural wording for archived categories', () {
      expect(text(2, 0, 0, 2), contains('Skipped 2 for archived categories.'));
    });
  });
}
