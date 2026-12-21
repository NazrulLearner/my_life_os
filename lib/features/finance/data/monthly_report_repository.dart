import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../work/data/work_repository.dart';
import '../domain/budget_month.dart';
import '../domain/monthly_report.dart';
import '../domain/transaction_type.dart';
import 'remittance_repository.dart';

/// Read-only queries for the Monthly Report. Never writes. Work and
/// remittance rows come through their own repositories (one mapping
/// each); the rest is small joins the report needs (currency comes
/// from the transaction's account).
class MonthlyReportRepository {
  MonthlyReportRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<MonthlyReport> getReport(BudgetMonth month, {String? today}) async {
    final db = await _appDatabase.database;
    final now = today ?? AppDates.today();
    final previous = month.previous;

    Future<List<ReportTransaction>> transactionsOf(BudgetMonth m) async {
      final rows = await db.rawQuery(
        '''
SELECT t.type, t.amount_minor, t.occurred_on, t.note,
       a.name AS account_name, a.currency_code AS currency,
       ta.name AS to_account_name, c.name AS category_name
FROM transactions t
JOIN accounts a ON a.id = t.account_id
LEFT JOIN accounts ta ON ta.id = t.to_account_id
LEFT JOIN categories c ON c.id = t.category_id
WHERE t.occurred_on >= ? AND t.occurred_on <= ?
ORDER BY t.occurred_on, t.id
''',
        [m.startDate, m.endDate],
      );
      return [
        for (final row in rows)
          ReportTransaction(
            date: row['occurred_on'] as String,
            type: TransactionType.fromCode(row['type'] as String),
            amountMinor: (row['amount_minor'] as num).toInt(),
            currency: row['currency'] as String,
            accountName: row['account_name'] as String,
            categoryName: row['category_name'] as String?,
            toAccountName: row['to_account_name'] as String?,
            note: row['note'] as String?,
          ),
      ];
    }

    final foodRows = await db.rawQuery(
      '''
SELECT b.amount_minor FROM budgets b
JOIN categories c ON c.id = b.category_id
WHERE b.month = ? AND lower(trim(c.name)) = 'food'
LIMIT 1
''',
      [month.key],
    );

    final recurringRows = await db.rawQuery(
      '''
SELECT r.title, r.kind, o.status,
       t.amount_minor AS confirmed_amount, t.occurred_on AS confirmed_on,
       a.currency_code AS currency
FROM recurring_occurrences o
JOIN recurring_rules r ON r.id = o.rule_id
LEFT JOIN transactions t ON t.id = o.transaction_id
LEFT JOIN accounts a ON a.id = t.account_id
WHERE o.period = ?
ORDER BY r.kind, r.title COLLATE NOCASE
''',
      [month.key],
    );

    final savingsRows = await db.rawQuery(
      '''
SELECT g.name AS goal_name, s.amount_minor, a.currency_code AS currency
FROM savings_allocations s
JOIN savings_goals g ON g.id = s.goal_id
JOIN accounts a ON a.id = s.account_id
WHERE s.occurred_on >= ? AND s.occurred_on <= ? AND s.occurred_on <= ?
ORDER BY s.occurred_on, s.id
''',
      [month.startDate, month.endDate, now],
    );

    final workEntries = await WorkRepository(_appDatabase).getEntries();
    final remittances = await RemittanceRepository(_appDatabase)
        .getRemittances();

    return MonthlyReport.build(
      month: month,
      today: now,
      transactions: await transactionsOf(month),
      previousTransactions: previous == null
          ? const []
          : await transactionsOf(previous),
      workEntries: workEntries,
      remittances: remittances,
      foodBudgetMinor: foodRows.isEmpty
          ? null
          : (foodRows.first['amount_minor'] as num).toInt(),
      recurring: [
        for (final row in recurringRows)
          ReportRecurringLine(
            title: row['title'] as String,
            kind: TransactionType.fromCode(row['kind'] as String),
            status: row['status'] as String,
            confirmedAmountMinor: (row['confirmed_amount'] as num?)?.toInt(),
            confirmedOn: row['confirmed_on'] as String?,
            currency: row['currency'] as String?,
          ),
      ],
      savings: [
        for (final row in savingsRows)
          ReportSavingsLine(
            goalName: row['goal_name'] as String,
            amountMinor: (row['amount_minor'] as num).toInt(),
            currency: row['currency'] as String,
          ),
      ],
    );
  }
}
