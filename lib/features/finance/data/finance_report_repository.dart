import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/finance_report.dart';

/// Read-only reporting queries. Reports never write to the database.
class FinanceReportRepository {
  FinanceReportRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<FinanceReport> getReport({
    required DateTime startDate,
    required DateTime endDate,
  }) async {
    final db = await _appDatabase.database;
    final start = AppDates.toDb(startDate);
    final end = AppDates.toDb(endDate);
    final today = AppDates.today();
    final effectiveEnd = end.compareTo(today) > 0 ? today : end;

    if (start.compareTo(effectiveEnd) > 0) {
      return const FinanceReport(
        incomeMinor: 0,
        expenseMinor: 0,
        transactionCount: 0,
        expenseByCategory: [],
        monthlyCashFlow: [],
      );
    }

    final totals = await db.rawQuery('''
SELECT
  COALESCE(SUM(CASE WHEN type = 'income' THEN amount_minor ELSE 0 END), 0) AS income_minor,
  COALESCE(SUM(CASE WHEN type = 'expense' THEN amount_minor ELSE 0 END), 0) AS expense_minor,
  COUNT(*) AS transaction_count
FROM transactions
WHERE occurred_on BETWEEN ? AND ?
  AND occurred_on <= ?
  AND type IN ('income', 'expense')
''', [start, effectiveEnd, today]);

    final categoryRows = await db.rawQuery('''
SELECT COALESCE(c.name, 'Uncategorised') AS category_name,
       SUM(t.amount_minor) AS amount_minor
FROM transactions t
LEFT JOIN categories c ON c.id = t.category_id
WHERE t.type = 'expense'
  AND t.occurred_on BETWEEN ? AND ?
  AND t.occurred_on <= ?
GROUP BY t.category_id, c.name
ORDER BY amount_minor DESC, category_name COLLATE NOCASE
''', [start, effectiveEnd, today]);

    // Same grouping for income, so you can see each source of income
    // (for example Salary vs Dorji tailoring) separately.
    final incomeRows = await db.rawQuery('''
SELECT COALESCE(c.name, 'Uncategorised') AS category_name,
       SUM(t.amount_minor) AS amount_minor
FROM transactions t
LEFT JOIN categories c ON c.id = t.category_id
WHERE t.type = 'income'
  AND t.occurred_on BETWEEN ? AND ?
  AND t.occurred_on <= ?
GROUP BY t.category_id, c.name
ORDER BY amount_minor DESC, category_name COLLATE NOCASE
''', [start, effectiveEnd, today]);

    // Show up to six months ending with the selected range's end month.
    final endMonth = DateTime(endDate.year, endDate.month);
    final chartStartMonth = DateTime(endMonth.year, endMonth.month - 5);
    final chartStart = AppDates.toDb(chartStartMonth);
    final chartEnd = AppDates.toDb(DateTime(endMonth.year, endMonth.month + 1, 0));
    final chartRows = await db.rawQuery('''
SELECT substr(occurred_on, 1, 7) AS month_key,
       SUM(CASE WHEN type = 'income' THEN amount_minor ELSE 0 END) AS income_minor,
       SUM(CASE WHEN type = 'expense' THEN amount_minor ELSE 0 END) AS expense_minor
FROM transactions
WHERE occurred_on BETWEEN ? AND ?
  AND occurred_on <= ?
  AND type IN ('income', 'expense')
GROUP BY substr(occurred_on, 1, 7)
ORDER BY month_key
''', [chartStart, chartEnd, today]);

    final chartByMonth = <String, MonthlyCashFlow>{
      for (final row in chartRows)
        row['month_key'] as String: MonthlyCashFlow(
          monthKey: row['month_key'] as String,
          incomeMinor: (row['income_minor'] as num).toInt(),
          expenseMinor: (row['expense_minor'] as num).toInt(),
        ),
    };
    final months = List<MonthlyCashFlow>.generate(6, (index) {
      final month = DateTime(chartStartMonth.year, chartStartMonth.month + index);
      final key = '${month.year.toString().padLeft(4, '0')}-${month.month.toString().padLeft(2, '0')}';
      return chartByMonth[key] ?? MonthlyCashFlow(
        monthKey: key,
        incomeMinor: 0,
        expenseMinor: 0,
      );
    });

    final totalRow = totals.first;
    return FinanceReport(
      incomeMinor: (totalRow['income_minor'] as num).toInt(),
      expenseMinor: (totalRow['expense_minor'] as num).toInt(),
      transactionCount: (totalRow['transaction_count'] as num).toInt(),
      expenseByCategory: categoryRows.map((row) => CategoryExpense(
        categoryName: row['category_name'] as String,
        amountMinor: (row['amount_minor'] as num).toInt(),
      )).toList(),
      monthlyCashFlow: months,
      incomeByCategory: incomeRows.map((row) => CategoryExpense(
        categoryName: row['category_name'] as String,
        amountMinor: (row['amount_minor'] as num).toInt(),
      )).toList(),
    );
  }
}
