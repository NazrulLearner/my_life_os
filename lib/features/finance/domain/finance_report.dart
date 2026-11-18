/// Aggregated finance figures for a selected date range.
class FinanceReport {
  const FinanceReport({
    required this.incomeMinor,
    required this.expenseMinor,
    required this.transactionCount,
    required this.expenseByCategory,
    required this.monthlyCashFlow,
    this.incomeByCategory = const [],
  });

  final int incomeMinor;
  final int expenseMinor;
  final int transactionCount;
  final List<CategoryExpense> expenseByCategory;

  /// Income grouped by category (the "source" of the income).
  /// Uses the same shape as the expense list: a name and a total.
  final List<CategoryExpense> incomeByCategory;
  final List<MonthlyCashFlow> monthlyCashFlow;

  int get netCashFlowMinor => incomeMinor - expenseMinor;
}

class CategoryExpense {
  const CategoryExpense({
    required this.categoryName,
    required this.amountMinor,
  });

  final String categoryName;
  final int amountMinor;
}

class MonthlyCashFlow {
  const MonthlyCashFlow({
    required this.monthKey,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  /// Month key in YYYY-MM format.
  final String monthKey;
  final int incomeMinor;
  final int expenseMinor;
}
