import 'budget_month.dart';

/// A spending limit for one expense category in one month, together with how
/// much has been spent so far. "Spent" is calculated, never stored.
class Budget {
  const Budget({
    required this.id,
    required this.categoryId,
    required this.categoryName,
    required this.categoryArchived,
    required this.month,
    required this.amountMinor,
    required this.spentMinor,
  });

  final int id;
  final int categoryId;
  final String categoryName;

  /// True when the category was archived later. The budget and its history
  /// are kept, but no NEW budgets can be made for that category.
  final bool categoryArchived;
  final BudgetMonth month;
  final int amountMinor;
  final int spentMinor;

  int get remainingMinor => amountMinor - spentMinor;
  bool get isOver => spentMinor > amountMinor;
  int get overMinor => isOver ? spentMinor - amountMinor : 0;

  /// 0.0 to 1.0, for a progress bar (never more than full).
  double get progress {
    if (amountMinor <= 0) return 0;
    return (spentMinor / amountMinor).clamp(0.0, 1.0);
  }

  /// Whole percent used. Can be above 100 when over budget.
  int get percentUsed {
    if (amountMinor <= 0) return 0;
    return (spentMinor * 100) ~/ amountMinor;
  }
}

/// All budgets of one month plus the totals.
class BudgetSummary {
  const BudgetSummary({
    required this.month,
    required this.phase,
    required this.budgets,
    required this.unbudgetedSpentMinor,
  });

  final BudgetMonth month;
  final BudgetMonthPhase phase;
  final List<Budget> budgets;

  /// Expenses in categories that have NO budget this month.
  final int unbudgetedSpentMinor;

  int get totalBudgetMinor =>
      budgets.fold<int>(0, (sum, item) => sum + item.amountMinor);

  /// Spent in the budgeted categories only.
  int get totalSpentMinor =>
      budgets.fold<int>(0, (sum, item) => sum + item.spentMinor);

  int get remainingMinor => totalBudgetMinor - totalSpentMinor;
  bool get isOver => totalSpentMinor > totalBudgetMinor;

  double get progress {
    if (totalBudgetMinor <= 0) return 0;
    return (totalSpentMinor / totalBudgetMinor).clamp(0.0, 1.0);
  }
}

/// What "Copy last month's budgets" did.
class CopyBudgetsResult {
  const CopyBudgetsResult({
    required this.sourceCount,
    required this.copied,
    required this.skippedExisting,
    required this.skippedArchived,
  });

  /// How many budgets the previous month has.
  final int sourceCount;
  final int copied;

  /// Skipped because this month already has a budget for the category.
  final int skippedExisting;

  /// Skipped because the category is archived (no new budgets for it).
  final int skippedArchived;

  /// A clear sentence for the person, e.g.
  /// "Copied 3 budgets from October 2026. Skipped 1 that already exists."
  String describe(String fromLabel) {
    if (sourceCount == 0) {
      return 'There are no budgets in $fromLabel to copy.';
    }
    final parts = <String>[];
    if (copied == 0) {
      parts.add('Nothing was copied from $fromLabel.');
    } else {
      parts.add('Copied $copied ${_budgets(copied)} from $fromLabel.');
    }
    if (skippedExisting > 0) {
      parts.add(
        'Skipped $skippedExisting that already ${skippedExisting == 1 ? 'exists' : 'exist'} '
        'in this month (nothing was overwritten).',
      );
    }
    if (skippedArchived > 0) {
      parts.add(
        'Skipped $skippedArchived for archived '
        '${skippedArchived == 1 ? 'category' : 'categories'}.',
      );
    }
    return parts.join(' ');
  }

  static String _budgets(int count) => count == 1 ? 'budget' : 'budgets';
}
