import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/migration_checks.dart';
import 'package:my_life_os/core/database/migrations.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';
import 'package:my_life_os/features/dashboard/domain/dashboard_stats.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/finance_transaction.dart';
import 'package:my_life_os/features/finance/domain/loan.dart';
import 'package:my_life_os/features/finance/domain/monthly_report.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';

// Dena-Paona accounting rules, the ones that must never drift:
// lending is not an expense, a repayment is not income, the
// remaining amount is principal minus payments, and currencies
// are never added together.

Loan loan({
  int id = 1,
  LoanKind kind = LoanKind.gave,
  String person = 'Rahim',
  int amountMinor = 100000,
  String currency = 'QAR',
  String occurredOn = '2026-12-01',
  String? dueOn,
  int paidMinor = 0,
  int paymentCount = 0,
  String? lastPaymentOn,
}) {
  return Loan(
    id: id,
    kind: kind,
    personName: person,
    amountMinor: amountMinor,
    currencyCode: currency,
    accountId: 1,
    accountName: 'Cash',
    transactionId: id,
    occurredOn: occurredOn,
    dueOn: dueOn,
    paidMinor: paidMinor,
    paymentCount: paymentCount,
    lastPaymentOn: lastPaymentOn,
  );
}

FinanceTransaction tx(TransactionType type, int amountMinor) {
  return FinanceTransaction(
    id: 1,
    type: type,
    amountMinor: amountMinor,
    occurredOn: DateTime(2026, 12, 10),
    accountId: 1,
    accountName: 'Cash',
    categoryId: type.hasCategory ? 1 : null,
    categoryName: type.hasCategory ? 'Food' : null,
  );
}

void main() {
  group('remaining / settled / overdue', () {
    test('part payment reduces the remaining amount', () {
      final item = loan(paidMinor: 40000, paymentCount: 1);
      expect(item.remainingMinor, 60000);
      expect(item.isSettled, isFalse);
      expect(item.hasPayments, isTrue);
    });

    test('fully paid is settled, remaining zero', () {
      final item = loan(paidMinor: 100000, paymentCount: 3);
      expect(item.remainingMinor, 0);
      expect(item.isSettled, isTrue);
      expect(item.settledFraction, 1);
    });

    test('overdue only when unsettled and past the due date', () {
      final open = loan(dueOn: '2026-12-20');
      expect(open.isOverdue('2026-12-20'), isFalse);
      expect(open.isOverdue('2026-12-21'), isTrue);
      expect(open.overdueDays('2026-12-28'), 8);

      final settled = loan(dueOn: '2026-12-20', paidMinor: 100000);
      expect(settled.isOverdue('2026-12-28'), isFalse);

      final noDue = loan();
      expect(noDue.isOverdue('2026-12-28'), isFalse);
    });
  });

  group('summary totals', () {
    test('paona and dena stay apart, currencies never summed', () {
      final summary = LoanSummary.from([
        loan(id: 1, kind: LoanKind.gave, paidMinor: 40000),
        loan(id: 2, kind: LoanKind.took, person: 'Karim', amountMinor: 50000),
        loan(
          id: 3,
          kind: LoanKind.gave,
          person: 'Rahim',
          amountMinor: 20000,
          currency: 'BDT',
        ),
        // Settled loans count nowhere.
        loan(id: 4, kind: LoanKind.gave, person: 'Done', paidMinor: 100000),
      ], '2026-12-28');

      expect(summary.byCurrency.length, 2);
      final bdt = summary.byCurrency.firstWhere((t) => t.currencyCode == 'BDT');
      final qar = summary.byCurrency.firstWhere((t) => t.currencyCode == 'QAR');
      expect(qar.paonaRemainingMinor, 60000);
      expect(qar.denaRemainingMinor, 50000);
      expect(bdt.paonaRemainingMinor, 20000);
      expect(bdt.denaRemainingMinor, 0);
    });

    test('per-person totals merge the same person and kind', () {
      final summary = LoanSummary.from([
        loan(id: 1, person: 'Rahim', paidMinor: 40000),
        loan(id: 2, person: 'rahim', amountMinor: 30000),
        loan(id: 3, person: 'Rahim', kind: LoanKind.took, amountMinor: 10000),
      ], '2026-12-28');

      expect(summary.byPerson.length, 2);
      final paona = summary.byPerson.firstWhere((p) => p.kind == LoanKind.gave);
      expect(paona.remainingMinor, 90000);
      expect(paona.loanCount, 2);
    });
  });

  group('loan money is not income or expense', () {
    test('dashboard month totals ignore loan movements', () {
      final totals = DashboardStats.monthTotals(
        [
          tx(TransactionType.income, 200000),
          tx(TransactionType.expense, 50000),
          // Lent 1,000 and received 400 back: balance moves,
          // income/expense must not.
          tx(TransactionType.loanOut, 100000),
          tx(TransactionType.loanIn, 40000),
        ],
        '2026-12',
        '2026-12-28',
      );
      expect(totals.incomeMinor, 200000);
      expect(totals.expenseMinor, 50000);
    });

    test('monthly report totals ignore loan movements', () {
      ReportTransaction reportTx(TransactionType type, int amount) {
        return ReportTransaction(
          date: '2026-12-10',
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
          reportTx(TransactionType.loanOut, 100000),
          reportTx(TransactionType.loanIn, 40000),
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

    test('loan types have no category and are not form types', () {
      expect(TransactionType.loanOut.hasCategory, isFalse);
      expect(TransactionType.loanIn.hasCategory, isFalse);
      expect(TransactionType.loanOut.isLoan, isTrue);
      expect(
        TransactionType.formTypes,
        isNot(contains(TransactionType.loanOut)),
      );
      expect(
        TransactionType.formTypes,
        isNot(contains(TransactionType.loanIn)),
      );
    });
  });

  group('migration v11', () {
    test('its shape check accepts the real SQL', () {
      expect(Migrations.latestVersion, greaterThanOrEqualTo(11));
      final v11 = Migrations.all.firstWhere((m) => m.version == 11);
      String tableSql(String name) =>
          v11.statements.firstWhere((s) => s.contains('CREATE TABLE $name ('));
      expect(
        MigrationChecks.isLoansV11Shape(
          tableSql('transactions'),
          tableSql('loans'),
          tableSql('loan_payments'),
        ),
        isTrue,
      );
      // A transactions table without the loan types must fail.
      expect(
        MigrationChecks.isLoansV11Shape(
          tableSql('transactions').replaceAll("'loan_out', 'loan_in'", "'x'"),
          tableSql('loans'),
          tableSql('loan_payments'),
        ),
        isFalse,
      );
    });
  });

  group('backup', () {
    Map<String, List<Map<String, Object?>>> tables({bool withLoans = true}) {
      return {
        'app_settings': [
          {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-20'},
        ],
        'accounts': [
          {
            'id': 1,
            'name': 'Cash',
            'type': 'cash',
            'currency_code': 'QAR',
            'opening_balance_minor': 500000,
            'is_archived': 0,
            'created_at': '2026-12-20',
            'updated_at': '2026-12-20',
          },
        ],
        'categories': <Map<String, Object?>>[],
        'transactions': [
          {
            'id': 1,
            'type': 'loan_out',
            'amount_minor': 100000,
            'account_id': 1,
            'to_account_id': null,
            'category_id': null,
            'occurred_on': '2026-12-01',
            'note': 'Loan given to Rahim (Dena-Paona)',
            'created_at': '2026-12-20',
            'updated_at': '2026-12-20',
          },
          {
            'id': 2,
            'type': 'loan_in',
            'amount_minor': 40000,
            'account_id': 1,
            'to_account_id': null,
            'category_id': null,
            'occurred_on': '2026-12-10',
            'note': 'Loan repayment received from Rahim (Dena-Paona)',
            'created_at': '2026-12-20',
            'updated_at': '2026-12-20',
          },
        ],
        'budgets': <Map<String, Object?>>[],
        'savings_goals': <Map<String, Object?>>[],
        'savings_allocations': <Map<String, Object?>>[],
        'remittances': <Map<String, Object?>>[],
        'tasks': <Map<String, Object?>>[],
        'work_jobs': <Map<String, Object?>>[],
        'work_entries': <Map<String, Object?>>[],
        'work_receipts': <Map<String, Object?>>[],
        'recurring_rules': <Map<String, Object?>>[],
        'recurring_occurrences': <Map<String, Object?>>[],
        if (withLoans) ...{
          'loans': [
            {
              'id': 1,
              'kind': 'gave',
              'person_name': 'Rahim',
              'amount_minor': 100000,
              'currency_code': 'QAR',
              'account_id': 1,
              'transaction_id': 1,
              'occurred_on': '2026-12-01',
              'due_on': '2027-01-01',
              'note': null,
              'created_at': '2026-12-20',
              'updated_at': '2026-12-20',
            },
          ],
          'loan_payments': [
            {
              'id': 1,
              'loan_id': 1,
              'amount_minor': 40000,
              'account_id': 1,
              'transaction_id': 2,
              'paid_on': '2026-12-10',
              'note': null,
              'created_at': '2026-12-20',
              'updated_at': '2026-12-20',
            },
          ],
        },
      };
    }

    test('round-trips loans and payments', () {
      final text = BackupFile.encode(
        exportedAt: DateTime.utc(2026, 12, 28),
        databaseSchemaVersion: 11,
        tables: tables(),
      );
      final backup = BackupFile.decode(text, appSchemaVersion: 11);
      expect(backup.tables['loans']!.single['person_name'], 'Rahim');
      expect(backup.tables['loan_payments']!.single['amount_minor'], 40000);
      expect(
        BackupFile.tablesInRestoreOrder.indexOf('loans'),
        greaterThan(BackupFile.tablesInRestoreOrder.indexOf('transactions')),
      );
      expect(
        BackupFile.tablesInRestoreOrder.indexOf('loan_payments'),
        greaterThan(BackupFile.tablesInRestoreOrder.indexOf('loans')),
      );
    });

    test('an old backup without loan tables still imports', () {
      final oldTables = tables(withLoans: false)
        ..['transactions'] = <Map<String, Object?>>[];
      final text = jsonEncode({
        'app': 'My Life OS',
        'backup_format_version': 1,
        'exported_at': '2026-12-20T00:00:00Z',
        'database_schema_version': 10,
        'tables': oldTables,
      });
      final backup = BackupFile.decode(text, appSchemaVersion: 11);
      expect(backup.tables.containsKey('loans'), isFalse);
      expect(backup.tables.containsKey('loan_payments'), isFalse);
    });

    test('a v11 backup missing the loan tables is refused', () {
      final text = jsonEncode({
        'app': 'My Life OS',
        'backup_format_version': 1,
        'exported_at': '2026-12-28T00:00:00Z',
        'database_schema_version': 11,
        'tables': tables(withLoans: false),
      });
      expect(
        () => BackupFile.decode(text, appSchemaVersion: 11),
        throwsA(isA<BackupException>()),
      );
    });

    test('a loan movement with a category is refused', () {
      final bad = tables();
      bad['transactions']!.first['category_id'] = 1;
      final text = BackupFile.encode(
        exportedAt: DateTime.utc(2026, 12, 28),
        databaseSchemaVersion: 11,
        tables: bad,
      );
      expect(
        () => BackupFile.decode(text, appSchemaVersion: 11),
        throwsA(isA<BackupException>()),
      );
    });
  });
  group('open list, settled screen and payment dropdown', () {
    test('openLoans keeps only unsettled, in order', () {
      final loans = [
        loan(id: 1),
        loan(id: 2, paidMinor: 100000, paymentCount: 1),
        loan(id: 3, kind: LoanKind.took, paidMinor: 40000, paymentCount: 1),
      ];
      expect(openLoans(loans).map((l) => l.id), [1, 3]);
    });

    test('settledLoans keeps only settled, newest settled first', () {
      final loans = [
        loan(id: 1),
        loan(
          id: 2,
          paidMinor: 100000,
          paymentCount: 2,
          lastPaymentOn: '2026-12-10',
        ),
        loan(
          id: 3,
          kind: LoanKind.took,
          paidMinor: 100000,
          paymentCount: 1,
          lastPaymentOn: '2026-12-20',
        ),
        // No payment date recorded: falls back to the loan date.
        loan(
          id: 4,
          occurredOn: '2026-12-15',
          paidMinor: 100000,
          paymentCount: 1,
        ),
      ];
      expect(settledLoans(loans).map((l) => l.id), [3, 4, 2]);
    });

    test('every loan is open or settled, never both', () {
      final loans = [
        loan(id: 1),
        loan(id: 2, paidMinor: 100000, paymentCount: 1),
        loan(id: 3, paidMinor: 99999, paymentCount: 5),
      ];
      final ids = [
        ...openLoans(loans).map((l) => l.id),
        ...settledLoans(loans).map((l) => l.id),
      ]..sort();
      expect(ids, [1, 2, 3]);
      expect(openLoans(const []), isEmpty);
      expect(settledLoans(const []), isEmpty);
    });

    // Settled loans for the filter tests: settled in Dec 2026
    // (this month), Nov 2026 (last month) and Oct 2026, plus one
    // still open that must never appear.
    List<Loan> settledFixture() => [
      loan(
        id: 1,
        person: 'Rahim Uddin',
        paidMinor: 100000,
        paymentCount: 2,
        lastPaymentOn: '2026-12-20',
      ),
      loan(
        id: 2,
        person: 'karim',
        kind: LoanKind.took,
        paidMinor: 100000,
        paymentCount: 1,
        lastPaymentOn: '2026-12-05',
      ),
      loan(
        id: 3,
        person: 'Rahima',
        paidMinor: 100000,
        paymentCount: 1,
        lastPaymentOn: '2026-11-15',
      ),
      loan(
        id: 4,
        person: 'Sakib',
        kind: LoanKind.took,
        paidMinor: 100000,
        paymentCount: 3,
        lastPaymentOn: '2026-10-31',
      ),
      loan(id: 5, person: 'Rahim Open'),
    ];

    test('settled name search is partial and case-insensitive', () {
      final loans = settledFixture();
      expect(
        filterSettledLoans(
          loans,
          query: 'rahim',
          today: '2026-12-28',
        ).map((l) => l.id),
        [1, 3],
      );
      expect(
        filterSettledLoans(
          loans,
          query: '  KAR ',
          today: '2026-12-28',
        ).map((l) => l.id),
        [2],
      );
      expect(
        filterSettledLoans(loans, query: 'nobody', today: '2026-12-28'),
        isEmpty,
      );
      // No query: every settled loan, newest first, open excluded.
      expect(filterSettledLoans(loans, today: '2026-12-28').map((l) => l.id), [
        1,
        2,
        3,
        4,
      ]);
    });

    test('settled date presets use the settled day', () {
      final loans = settledFixture();
      expect(
        filterSettledLoans(
          loans,
          dateFilter: SettledDateFilter.thisMonth,
          today: '2026-12-28',
        ).map((l) => l.id),
        [1, 2],
      );
      expect(
        filterSettledLoans(
          loans,
          dateFilter: SettledDateFilter.lastMonth,
          today: '2026-12-28',
        ).map((l) => l.id),
        [3],
      );
      // January: last month is December of the year before.
      expect(
        filterSettledLoans(
          loans,
          dateFilter: SettledDateFilter.lastMonth,
          today: '2027-01-10',
        ).map((l) => l.id),
        [1, 2],
      );
    });

    test('settled custom range is inclusive on both ends', () {
      final loans = settledFixture();
      expect(
        filterSettledLoans(
          loans,
          dateFilter: SettledDateFilter.custom,
          today: '2026-12-28',
          customStart: '2026-11-15',
          customEnd: '2026-12-05',
        ).map((l) => l.id),
        [2, 3],
      );
      // Open-ended custom range.
      expect(
        filterSettledLoans(
          loans,
          dateFilter: SettledDateFilter.custom,
          today: '2026-12-28',
          customStart: '2026-12-06',
        ).map((l) => l.id),
        [1],
      );
    });

    test('settled name, kind and date filters combine', () {
      final loans = settledFixture();
      expect(
        filterSettledLoans(
          loans,
          query: 'rahim',
          kind: LoanKind.gave,
          dateFilter: SettledDateFilter.thisMonth,
          today: '2026-12-28',
        ).map((l) => l.id),
        [1],
      );
      expect(
        filterSettledLoans(
          loans,
          kind: LoanKind.took,
          today: '2026-12-28',
        ).map((l) => l.id),
        [2, 4],
      );
    });

    test('payment dropdown: most overdue first, settled excluded', () {
      final loans = [
        loan(id: 1, person: 'NoDue'),
        loan(id: 2, person: 'DueSoon', dueOn: '2027-01-05'),
        loan(id: 3, person: 'OverdueLittle', dueOn: '2026-12-25'),
        loan(id: 4, person: 'OverdueMost', dueOn: '2026-12-01'),
        loan(
          id: 5,
          person: 'Settled',
          dueOn: '2026-11-01',
          paidMinor: 100000,
          paymentCount: 1,
        ),
        loan(id: 6, person: 'DueLater', dueOn: '2027-02-01'),
      ];
      expect(openLoansForPayment(loans, '2026-12-28').map((l) => l.id), [
        4,
        3,
        2,
        6,
        1,
      ]);
      expect(openLoansForPayment(const [], '2026-12-28'), isEmpty);
    });
  });
}
