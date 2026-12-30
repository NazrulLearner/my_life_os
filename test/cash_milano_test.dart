import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/migration_checks.dart';
import 'package:my_life_os/core/database/migrations.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';
import 'package:my_life_os/features/dashboard/domain/dashboard_stats.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/cash_reconciliation.dart';
import 'package:my_life_os/features/finance/domain/delete_impact.dart';
import 'package:my_life_os/features/finance/domain/finance_transaction.dart';
import 'package:my_life_os/features/finance/domain/monthly_report.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';

// Cash milano accounting rules, the ones that must never drift:
// difference = counted - app balance, record-only never moves the
// balance, an adjustment moves it exactly to the counted amount
// (with a reason), deleting reverses it exactly, and adjustments
// are never income or expense. Plus the schema v12 foundation:
// all five modules' tables, migration shape and backup rules.

CashReconciliation record({
  int counted = 105000,
  int appBalance = 100000,
  bool adjusted = true,
}) {
  return CashReconciliation(
    id: 1,
    accountId: 1,
    accountName: 'Cash',
    currencyCode: 'QAR',
    countedMinor: counted,
    appBalanceMinor: appBalance,
    differenceMinor: counted - appBalance,
    adjusted: adjusted,
    transactionId: adjusted ? 9 : null,
    reason: adjusted ? 'Forgot a purchase' : null,
    reconciledOn: '2026-12-28',
  );
}

FinanceTransaction tx(TransactionType type, int amountMinor) {
  return FinanceTransaction(
    id: 1,
    type: type,
    amountMinor: amountMinor,
    occurredOn: DateTime(2026, 12, 28),
    accountId: 1,
    accountName: 'Cash',
    categoryId: type.hasCategory ? 1 : null,
    categoryName: type.hasCategory ? 'Food' : null,
  );
}

void main() {
  group('difference and adjustment direction', () {
    test('counted more than app: positive difference, adjustment in', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 105000,
        appBalanceMinor: 100000,
        choice: ReconciliationChoice.adjust,
        reason: 'Found cash in another pocket',
      );
      expect(plan.differenceMinor, 5000);
      expect(plan.adjusted, isTrue);
      expect(plan.adjustmentType, TransactionType.adjustmentIn);
      expect(plan.adjustmentAmountMinor, 5000);
      expect(plan.balanceAfterMinor, 105000);
    });

    test('counted less than app: negative difference, adjustment out', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 97000,
        appBalanceMinor: 100000,
        choice: ReconciliationChoice.adjust,
        reason: 'Forgot to record a purchase',
      );
      expect(plan.differenceMinor, -3000);
      expect(plan.adjustmentType, TransactionType.adjustmentOut);
      expect(plan.adjustmentAmountMinor, 3000);
      expect(plan.balanceAfterMinor, 97000);
    });

    test('negative app balance still differences correctly', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 0,
        appBalanceMinor: -2000,
        choice: ReconciliationChoice.adjust,
        reason: 'Wallet is empty',
      );
      expect(plan.differenceMinor, 2000);
      expect(plan.adjustmentType, TransactionType.adjustmentIn);
      expect(plan.balanceAfterMinor, 0);
    });

    test('matched count: zero difference, nothing to adjust', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 100000,
        appBalanceMinor: 100000,
        choice: ReconciliationChoice.adjust,
      );
      expect(plan.differenceMinor, 0);
      // Adjusting a match records the match; no transaction, and
      // no reason is needed because nothing is adjusted.
      expect(plan.adjusted, isFalse);
      expect(plan.adjustmentType, isNull);
      expect(plan.balanceAfterMinor, 100000);
    });
  });

  group('record only vs adjusted', () {
    test('record only never moves the balance', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 90000,
        appBalanceMinor: 100000,
        choice: ReconciliationChoice.recordOnly,
      );
      expect(plan.differenceMinor, -10000);
      expect(plan.adjusted, isFalse);
      expect(plan.adjustmentType, isNull);
      expect(plan.balanceAfterMinor, 100000);
    });

    test('adjustment without a reason is refused', () {
      for (final reason in [null, '', '   ']) {
        expect(
          () => ReconciliationPlan.plan(
            countedMinor: 90000,
            appBalanceMinor: 100000,
            choice: ReconciliationChoice.adjust,
            reason: reason,
          ),
          throwsArgumentError,
        );
      }
    });

    test('record only may keep an optional note, cleaned', () {
      final plan = ReconciliationPlan.plan(
        countedMinor: 90000,
        appBalanceMinor: 100000,
        choice: ReconciliationChoice.recordOnly,
        reason: '  will check tomorrow  ',
      );
      expect(plan.reason, 'will check tomorrow');
    });

    test('negative counted amount is refused', () {
      expect(
        () => ReconciliationPlan.plan(
          countedMinor: -1,
          appBalanceMinor: 100000,
          choice: ReconciliationChoice.recordOnly,
        ),
        throwsArgumentError,
      );
    });
  });

  group('delete reversal', () {
    test('deleting an adjusted record reverses exactly', () {
      final adjusted = record();
      expect(adjusted.balanceEffectMinor, 5000);
      // Balance was corrected 100000 -> 105000; deleting returns it.
      expect(balanceAfterDeletingReconciliation(105000, adjusted), 100000);
    });

    test('deleting an adjustment-out record adds the money back', () {
      final adjusted = record(counted: 97000);
      expect(adjusted.balanceEffectMinor, -3000);
      expect(balanceAfterDeletingReconciliation(97000, adjusted), 100000);
    });

    test('deleting a record-only count changes no balance', () {
      final recorded = record(adjusted: false);
      expect(recorded.balanceEffectMinor, 0);
      expect(balanceAfterDeletingReconciliation(100000, recorded), 100000);
    });
  });

  group('adjustments are not income or expense', () {
    test('dashboard month totals ignore adjustments', () {
      final totals = DashboardStats.monthTotals(
        [
          tx(TransactionType.income, 200000),
          tx(TransactionType.expense, 50000),
          tx(TransactionType.adjustmentIn, 5000),
          tx(TransactionType.adjustmentOut, 3000),
        ],
        '2026-12',
        '2026-12-28',
      );
      expect(totals.incomeMinor, 200000);
      expect(totals.expenseMinor, 50000);
    });

    test('monthly report totals ignore adjustments', () {
      ReportTransaction reportTx(TransactionType type, int amount) {
        return ReportTransaction(
          date: '2026-12-28',
          type: type,
          amountMinor: amount,
          currency: 'QAR',
          accountName: 'Cash',
          categoryName: type.hasCategory ? 'Food' : null,
        );
      }

      final report = MonthlyReport.build(
        month: BudgetMonth(2026, 12),
        today: '2026-12-28',
        transactions: [
          reportTx(TransactionType.income, 200000),
          reportTx(TransactionType.expense, 50000),
          reportTx(TransactionType.adjustmentIn, 5000),
          reportTx(TransactionType.adjustmentOut, 3000),
        ],
        previousTransactions: const [],
        workEntries: const [],
        remittances: const [],
        foodBudgetMinor: null,
        recurring: const [],
        savings: const [],
      );
      final qar = report.totals.singleWhere((t) => t.currency == 'QAR');
      expect(qar.incomeMinor, 200000);
      expect(qar.expenseMinor, 50000);
    });

    test('adjustment types have no category and are not form types', () {
      expect(TransactionType.adjustmentIn.hasCategory, isFalse);
      expect(TransactionType.adjustmentOut.hasCategory, isFalse);
      expect(TransactionType.adjustmentIn.isAdjustment, isTrue);
      expect(TransactionType.adjustmentIn.isInflow, isTrue);
      expect(TransactionType.adjustmentOut.isOutflow, isTrue);
      expect(
        TransactionType.formTypes,
        isNot(contains(TransactionType.adjustmentIn)),
      );
      expect(
        TransactionType.formTypes,
        isNot(contains(TransactionType.adjustmentOut)),
      );
    });
  });

  group('migration v12', () {
    Map<String, String> v12Tables() {
      final v12 = Migrations.all.firstWhere((m) => m.version == 12);
      String tableSql(String name) =>
          v12.statements.firstWhere((s) => s.contains('CREATE TABLE $name ('));
      return {
        for (final name in [
          'transactions',
          'cash_reconciliations',
          'documents',
          'document_renewals',
          'bills',
          'bill_payments',
          'salary_slips',
          'salary_deductions',
          'home_entries',
          'home_budgets',
        ])
          name: tableSql(name),
      };
    }

    test('is the latest and its shape check accepts the real SQL', () {
      expect(Migrations.latestVersion, 12);
      expect(MigrationChecks.isFiveModulesV12Shape(v12Tables()), isTrue);
    });

    test('shape check rejects broken tables', () {
      final noAdjustment = v12Tables();
      noAdjustment['transactions'] = noAdjustment['transactions']!.replaceAll(
        "'adjustment_in', 'adjustment_out'",
        "'x'",
      );
      expect(MigrationChecks.isFiveModulesV12Shape(noAdjustment), isFalse);

      final badDifference = v12Tables();
      badDifference['cash_reconciliations'] =
          badDifference['cash_reconciliations']!.replaceAll(
            'difference_minor = counted_minor - app_balance_minor',
            'difference_minor >= 0',
          );
      expect(MigrationChecks.isFiveModulesV12Shape(badDifference), isFalse);

      final doublePayable = v12Tables();
      doublePayable['bill_payments'] = doublePayable['bill_payments']!
          .replaceAll('UNIQUE (bill_id, period_key)', 'CHECK (1)');
      expect(MigrationChecks.isFiveModulesV12Shape(doublePayable), isFalse);
    });
  });

  group('backup v12', () {
    Map<String, List<Map<String, Object?>>> tables() {
      Map<String, Object?> txn(
        int id,
        String type,
        int amount,
        int? categoryId,
        String date,
      ) => {
        'id': id,
        'type': type,
        'amount_minor': amount,
        'account_id': 1,
        'to_account_id': null,
        'category_id': categoryId,
        'occurred_on': date,
        'note': null,
        'created_at': '2026-12-28',
        'updated_at': '2026-12-28',
      };
      return {
        'app_settings': [
          {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-28'},
        ],
        'accounts': [
          {
            'id': 1,
            'name': 'Cash',
            'type': 'cash',
            'currency_code': 'QAR',
            'opening_balance_minor': 100000,
            'is_archived': 0,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'categories': [
          {
            'id': 1,
            'name': 'Bills',
            'kind': 'expense',
            'sort_order': 1,
            'is_archived': 0,
          },
          {
            'id': 2,
            'name': 'Salary',
            'kind': 'income',
            'sort_order': 1,
            'is_archived': 0,
          },
        ],
        'transactions': [
          txn(1, 'adjustment_in', 5000, null, '2026-12-28'),
          txn(2, 'expense', 30000, 1, '2026-12-09'),
          txn(3, 'income', 200000, 2, '2026-12-28'),
        ],
        'budgets': [],
        'savings_goals': [],
        'savings_allocations': [],
        'remittances': [],
        'tasks': [],
        'work_jobs': [],
        'work_entries': [],
        'work_receipts': [],
        'recurring_rules': [],
        'recurring_occurrences': [],
        'loans': [],
        'loan_payments': [],
        'cash_reconciliations': [
          {
            'id': 1,
            'account_id': 1,
            'counted_minor': 105000,
            'app_balance_minor': 100000,
            'difference_minor': 5000,
            'adjusted': 1,
            'transaction_id': 1,
            'reason': 'Found cash in another pocket',
            'reconciled_on': '2026-12-28',
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'documents': [
          {
            'id': 1,
            'title': 'Passport',
            'type_code': 'passport',
            'type_label': null,
            'holder_name': 'Mohammed',
            'document_number': null,
            'issued_on': '2026-01-01',
            'expiry_on': '2030-01-01',
            'remind_days_before': 30,
            'note': null,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'document_renewals': [
          {
            'id': 1,
            'document_id': 1,
            'previous_expiry_on': '2025-01-01',
            'new_expiry_on': '2030-01-01',
            'renewed_on': '2026-12-01',
            'note': null,
            'created_at': '2026-12-28',
          },
        ],
        'bills': [
          {
            'id': 1,
            'name': 'Internet',
            'amount_minor': 30000,
            'is_variable': 0,
            'account_id': 1,
            'category_id': 1,
            'frequency': 'monthly',
            'anchor_date': '2026-12-10',
            'remind_days_before': 3,
            'is_active': 1,
            'note': null,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'bill_payments': [
          {
            'id': 1,
            'bill_id': 1,
            'period_key': '2026-12',
            'due_on': '2026-12-10',
            'amount_minor': 30000,
            'account_id': 1,
            'transaction_id': 2,
            'paid_on': '2026-12-09',
            'note': null,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'salary_slips': [
          {
            'id': 1,
            'period': '2026-12',
            'job_id': null,
            'employer_name': 'Company',
            'expected_minor': 210000,
            'actual_received_minor': 200000,
            'received_on': '2026-12-28',
            'account_id': 1,
            'transaction_id': 3,
            'status': 'received',
            'note': null,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'salary_deductions': [
          {
            'id': 1,
            'slip_id': 1,
            'name': 'Food',
            'amount_minor': 10000,
            'sort_order': 0,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'home_entries': [
          {
            'id': 1,
            'kind': 'income',
            'category_code': 'remittance',
            'member_name': 'Mother',
            'amount_minor': 500000,
            'occurred_on': '2026-12-20',
            'note': null,
            'remittance_id': null,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
        'home_budgets': [
          {
            'id': 1,
            'category_code': 'food',
            'month': '2026-12',
            'amount_minor': 300000,
            'created_at': '2026-12-28',
            'updated_at': '2026-12-28',
          },
        ],
      };
    }

    String encode(Map<String, List<Map<String, Object?>>> data, int schema) {
      return BackupFile.encode(
        exportedAt: DateTime.utc(2026, 12, 28),
        databaseSchemaVersion: schema,
        tables: data,
      );
    }

    test('round-trips all nine new tables in restore order', () {
      final backup = BackupFile.decode(
        encode(tables(), 12),
        appSchemaVersion: 12,
      );
      expect(backup.tables['cash_reconciliations']!.single['adjusted'], 1);
      expect(backup.tables['documents']!.single['title'], 'Passport');
      expect(backup.tables['document_renewals']!.single['document_id'], 1);
      expect(backup.tables['bills']!.single['name'], 'Internet');
      expect(backup.tables['bill_payments']!.single['period_key'], '2026-12');
      expect(backup.tables['salary_slips']!.single['status'], 'received');
      expect(backup.tables['salary_deductions']!.single['amount_minor'], 10000);
      expect(backup.tables['home_entries']!.single['kind'], 'income');
      expect(backup.tables['home_budgets']!.single['month'], '2026-12');

      int order(String table) => BackupFile.tablesInRestoreOrder.indexOf(table);
      expect(order('cash_reconciliations'), greaterThan(order('transactions')));
      expect(order('document_renewals'), greaterThan(order('documents')));
      expect(order('bills'), greaterThan(order('categories')));
      expect(order('bill_payments'), greaterThan(order('bills')));
      expect(order('salary_slips'), greaterThan(order('work_jobs')));
      expect(order('salary_deductions'), greaterThan(order('salary_slips')));
      expect(order('home_entries'), greaterThan(order('remittances')));
    });

    test('a pre-v12 backup without the new tables still imports', () {
      final old = tables()
        ..remove('cash_reconciliations')
        ..remove('documents')
        ..remove('document_renewals')
        ..remove('bills')
        ..remove('bill_payments')
        ..remove('salary_slips')
        ..remove('salary_deductions')
        ..remove('home_entries')
        ..remove('home_budgets')
        ..['transactions'] = <Map<String, Object?>>[];
      final text = jsonEncode({
        'app': 'My Life OS',
        'backup_format_version': 1,
        'exported_at': '2026-12-28T00:00:00Z',
        'database_schema_version': 11,
        'tables': old,
      });
      final backup = BackupFile.decode(text, appSchemaVersion: 12);
      expect(backup.tables.containsKey('cash_reconciliations'), isFalse);
      expect(backup.tables.containsKey('home_budgets'), isFalse);
    });

    test('a v12 backup missing a new table is refused', () {
      for (final missing in [
        'cash_reconciliations',
        'documents',
        'bills',
        'salary_slips',
        'home_entries',
      ]) {
        final damaged = tables()..remove(missing);
        final text = jsonEncode({
          'app': 'My Life OS',
          'backup_format_version': 1,
          'exported_at': '2026-12-28T00:00:00Z',
          'database_schema_version': 12,
          'tables': damaged,
        });
        expect(
          () => BackupFile.decode(text, appSchemaVersion: 12),
          throwsA(isA<BackupException>()),
          reason: missing,
        );
      }
    });

    test('dishonest rows are refused', () {
      void expectRefused(
        void Function(Map<String, List<Map<String, Object?>>>) damage,
      ) {
        final damaged = tables();
        damage(damaged);
        expect(
          () => BackupFile.decode(encode(damaged, 12), appSchemaVersion: 12),
          throwsA(isA<BackupException>()),
        );
      }

      // Adjustment transaction with a category.
      expectRefused((t) => t['transactions']!.first['category_id'] = 1);
      // Difference that is not counted - app balance.
      expectRefused(
        (t) => t['cash_reconciliations']!.single['difference_minor'] = 4000,
      );
      // Adjusted without a reason.
      expectRefused((t) => t['cash_reconciliations']!.single['reason'] = ' ');
      // Record-only but linking a transaction.
      expectRefused((t) {
        t['cash_reconciliations']!.single['adjusted'] = 0;
      });
      // Expiry before issue.
      expectRefused((t) => t['documents']!.single['expiry_on'] = '2025-01-01');
      // Fixed bill without an amount.
      expectRefused((t) => t['bills']!.single['amount_minor'] = null);
      // Salary slip expected but already received.
      expectRefused((t) => t['salary_slips']!.single['status'] = 'expected');
      // Home expense linked to a remittance.
      expectRefused((t) {
        t['home_entries']!.single['kind'] = 'expense';
        t['home_entries']!.single['remittance_id'] = 1;
      });
    });
  });

  group('delete impact', () {
    test('counts the new linked records', () {
      const impact = DeleteImpact(
        transactions: 2,
        cashReconciliations: 1,
        bills: 1,
        billPayments: 3,
        salarySlips: 1,
        salaryDeductions: 2,
        homeEntries: 1,
      );
      expect(impact.totalLinked, 11);
      expect(impact.lines.single, contains('1 Cash milano record'));
      expect(impact.lines.single, contains('3 bill payments'));
      expect(impact.lines.single, contains('1 salary slip'));
      expect(impact.lines.single, contains('1 barir hishab entry'));
    });
  });
}
