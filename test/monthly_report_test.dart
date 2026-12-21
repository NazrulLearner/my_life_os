import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/monthly_report.dart';
import 'package:my_life_os/features/finance/domain/remittance.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';

ReportTransaction tx(
  String date,
  TransactionType type,
  int minor, {
  String currency = 'QAR',
  String? category,
  String account = 'Cash',
  String? toAccount,
  String? note,
}) => ReportTransaction(
  date: date,
  type: type,
  amountMinor: minor,
  currency: currency,
  accountName: account,
  categoryName: category,
  toAccountName: toAccount,
  note: note,
);

MonthlyReport build({
  List<ReportTransaction> transactions = const [],
  List<ReportTransaction> previous = const [],
  List<WorkEntry> work = const [],
  List<Remittance> remittances = const [],
  int? foodBudget,
  List<ReportRecurringLine> recurring = const [],
  List<ReportSavingsLine> savings = const [],
}) => MonthlyReport.build(
  month: BudgetMonth(2026, 12),
  today: '2026-12-21',
  transactions: transactions,
  previousTransactions: previous,
  workEntries: work,
  remittances: remittances,
  foodBudgetMinor: foodBudget,
  recurring: recurring,
  savings: savings,
);

void main() {
  group('aggregation', () {
    test('transfers and future dates excluded, currencies separate', () {
      final report = build(
        transactions: [
          tx('2026-12-01', TransactionType.income, 300000, category: 'Salary'),
          tx('2026-12-05', TransactionType.expense, 50000, category: 'Food'),
          tx('2026-12-06', TransactionType.transfer, 100000, toAccount: 'Bank'),
          // Future-dated: not counted yet.
          tx('2026-12-25', TransactionType.expense, 99900, category: 'Food'),
          // Another currency is never added into QAR.
          tx(
            '2026-12-07',
            TransactionType.expense,
            200000,
            currency: 'BDT',
            category: 'Family',
          ),
          // Other month ignored.
          tx('2026-11-30', TransactionType.income, 11100, category: 'Salary'),
        ],
      );
      expect(report.totals.length, 2);
      final qar = report.totals.first;
      expect(qar.currency, 'QAR');
      expect(qar.incomeMinor, 300000);
      expect(qar.expenseMinor, 50000);
      expect(qar.netMinor, 250000);
      final bdt = report.totals[1];
      expect(bdt.currency, 'BDT');
      expect(bdt.expenseMinor, 200000);
      // CSV rows: transfer kept, future and other-month dropped.
      expect(report.transactions.length, 4);
    });

    test('remittance counted once via its linked expense', () {
      final remittance = Remittance(
        id: 1,
        receiverName: 'Home',
        amountSentMinor: 100000,
        feeMinor: 1500,
        exchangeRateMicro: 30250000,
        amountReceivedMinor: 3025000,
        method: RemittanceMethod.exchangeHouse,
        status: RemittanceStatus.received,
        sentOn: '2026-12-10',
        accountId: 1,
        accountName: 'Cash',
        transactionId: 9,
      );
      final report = build(
        transactions: [
          // The ONE linked expense: sent + fee.
          tx(
            '2026-12-10',
            TransactionType.expense,
            101500,
            category: 'Remittance',
          ),
        ],
        remittances: [remittance],
      );
      expect(report.totals.single.expenseMinor, 101500);
      expect(report.remittanceCount, 1);
      expect(report.remittanceSentMinor, 100000);
      expect(report.remittanceFeeMinor, 1500);
      expect(report.remittanceReceivedMinor, 3025000);
      expect(report.remittancePendingCount, 0);
    });

    test('category totals sorted with percent share per currency', () {
      final report = build(
        transactions: [
          tx('2026-12-02', TransactionType.expense, 30000, category: 'Food'),
          tx('2026-12-03', TransactionType.expense, 10000, category: 'Food'),
          tx('2026-12-04', TransactionType.expense, 60000, category: 'Bills'),
          tx('2026-12-01', TransactionType.income, 80000, category: 'Salary'),
          tx(
            '2026-12-08',
            TransactionType.income,
            20000,
            category: 'Work income',
          ),
        ],
      );
      expect(report.expenseByCategory.map((r) => r.categoryName), [
        'Bills',
        'Food',
      ]);
      expect(report.expenseByCategory.first.percent, 60.0);
      expect(report.expenseByCategory[1].percent, 40.0);
      expect(report.incomeByCategory.first.categoryName, 'Salary');
      expect(report.incomeByCategory.first.percent, 80.0);
      // Food spent picked up for the food section.
      expect(report.foodSpentByCurrency.single.spentMinor, 40000);
    });

    test('previous month compare only when it has data', () {
      final noPrevious = build(
        transactions: [
          tx('2026-12-01', TransactionType.income, 100000, category: 'Salary'),
        ],
      );
      expect(noPrevious.changes, isEmpty);
      expect(noPrevious.previousMonthLabel, isNull);

      final report = build(
        transactions: [
          tx('2026-12-01', TransactionType.income, 150000, category: 'Salary'),
          tx('2026-12-05', TransactionType.expense, 50000, category: 'Food'),
        ],
        previous: [
          tx('2026-11-01', TransactionType.income, 100000, category: 'Salary'),
          tx('2026-11-05', TransactionType.expense, 50000, category: 'Food'),
          tx('2026-11-06', TransactionType.transfer, 70000, toAccount: 'Bank'),
        ],
      );
      expect(report.previousMonthLabel, 'November 2026');
      final change = report.changes.single;
      expect(change.incomeDeltaMinor, 50000);
      expect(change.incomePercentTenths, 500); // +50.0%
      expect(change.expenseDeltaMinor, 0);
      expect(change.expensePercentTenths, 0);
      expect(change.netDeltaMinor, 50000);
      expect(change.netPercentTenths, 1000); // net 500 -> 1000, +100%
    });

    test('empty month: everything empty, no fake numbers', () {
      final report = build();
      expect(report.hasMoneyData, isFalse);
      expect(report.totals, isEmpty);
      expect(report.expenseByCategory, isEmpty);
      expect(report.hasWork, isFalse);
      expect(report.hasRemittance, isFalse);
      expect(report.hasFood, isFalse);
      expect(report.hasSavings, isFalse);
      expect(report.changes, isEmpty);
      final text = monthlyReportText(report);
      expect(text, contains('Nothing recorded this month.'));
      expect(text, isNot(contains('QAR 0.00')));
    });

    test('work, recurring and savings sections aggregate', () {
      final report = build(
        work: [
          const WorkEntry(
            id: 1,
            kind: WorkKind.duty,
            workDate: '2026-12-20',
            basicMinutes: 600,
            overtimeMinutes: 60,
            receivedMinor: 0,
          ),
          const WorkEntry(
            id: 2,
            kind: WorkKind.extra,
            workDate: '2026-12-15',
            basicMinutes: 0,
            overtimeMinutes: 0,
            title: 'Plumbing',
            promisedMinor: 77000,
            receivedMinor: 60000,
          ),
        ],
        recurring: const [
          ReportRecurringLine(
            title: 'Room rent',
            kind: TransactionType.expense,
            status: 'confirmed',
            confirmedAmountMinor: 80000,
            confirmedOn: '2026-12-10',
            currency: 'QAR',
          ),
          ReportRecurringLine(
            title: 'Salary',
            kind: TransactionType.income,
            status: 'pending',
          ),
        ],
        savings: const [
          ReportSavingsLine(
            goalName: 'Emergency',
            amountMinor: 50000,
            currency: 'QAR',
          ),
          ReportSavingsLine(
            goalName: 'Emergency',
            amountMinor: -10000,
            currency: 'QAR',
          ),
        ],
        foodBudget: 100000,
      );
      expect(report.work.dutyDays, 1);
      expect(report.work.overtimeMinutes, 60);
      expect(report.work.extraJobs, 1);
      expect(report.work.owedMinor, 17000);
      expect(report.recurring.length, 2);
      expect(report.savingsByCurrency.single.netMinor, 40000);
      expect(report.savingsByCurrency.single.count, 2);
      expect(report.foodBudgetMinor, 100000);
    });
  });

  group('text report', () {
    test('contains the same numbers as the screen', () {
      final report = build(
        transactions: [
          tx('2026-12-01', TransactionType.income, 300000, category: 'Salary'),
          tx('2026-12-05', TransactionType.expense, 50000, category: 'Food'),
        ],
        previous: [
          tx('2026-11-01', TransactionType.income, 200000, category: 'Salary'),
        ],
      );
      final text = monthlyReportText(report);
      expect(text, contains('Monthly report: December 2026'));
      expect(text, contains('Income (QAR): QAR 3,000.00'));
      expect(text, contains('Expense (QAR): QAR 500.00'));
      expect(text, contains('Net (QAR): QAR 2,500.00'));
      expect(text, contains('- Food: QAR 500.00 (100.0%)'));
      expect(text, contains('Compared with November 2026'));
      expect(text, contains('+QAR 1,000.00 (+50.0%)'));
    });
  });

  group('CSV export', () {
    test('BOM, header, quoting and Bangla survive', () {
      final report = build(
        transactions: [
          tx(
            '2026-12-02',
            TransactionType.expense,
            125050,
            category: 'Food',
            note: 'বাজার, চাল "ভালো"\nদ্বিতীয় লাইন',
          ),
          tx(
            '2026-12-03',
            TransactionType.transfer,
            50000,
            toAccount: 'Bank, main',
          ),
        ],
      );
      final bytes = monthlyTransactionsCsv(report);
      expect(bytes.sublist(0, 3), [0xEF, 0xBB, 0xBF]);
      final csv = utf8.decode(bytes.sublist(3));
      final lines = csv.split('\r\n');
      expect(lines.first, 'date,type,category,account,amount,currency,note');
      expect(
        csv,
        contains(
          '2026-12-02,expense,Food,Cash,1250.50,QAR,'
          '"বাজার, চাল ""ভালো""\nদ্বিতীয় লাইন"',
        ),
      );
      expect(
        csv,
        contains('2026-12-03,transfer,,"Cash -> Bank, main",500.00,QAR,'),
      );
      expect(csv.endsWith('\r\n'), isTrue);
      expect(
        monthlyCsvFileName(BudgetMonth(2026, 12)),
        'my_life_os_2026-12.csv',
      );
    });

    test('empty month CSV is header only', () {
      final bytes = monthlyTransactionsCsv(build());
      expect(
        utf8.decode(bytes.sublist(3)),
        'date,type,category,account,amount,currency,note\r\n',
      );
    });
  });
}
