import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/dashboard/domain/dashboard_stats.dart';
import 'package:my_life_os/features/finance/domain/account.dart';
import 'package:my_life_os/features/finance/domain/account_type.dart';
import 'package:my_life_os/features/finance/domain/budget.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/finance_transaction.dart';
import 'package:my_life_os/features/finance/domain/remittance.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';

FinanceTransaction tx(
  TransactionType type,
  int amountMinor,
  String date, {
  String? category,
  int id = 1,
}) {
  final parts = date.split('-');
  return FinanceTransaction(
    id: id,
    type: type,
    amountMinor: amountMinor,
    occurredOn: DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    ),
    accountId: 1,
    accountName: 'Cash',
    categoryId: category == null ? null : 1,
    categoryName: category,
  );
}

AccountWithBalance account(
  String name,
  int balanceMinor, {
  String currency = 'QAR',
  int setAsideMinor = 0,
  bool archived = false,
  int id = 1,
}) {
  return AccountWithBalance(
    account: Account(
      id: id,
      name: name,
      type: AccountType.cash,
      currencyCode: currency,
      openingBalanceMinor: 0,
      isArchived: archived,
    ),
    balanceMinor: balanceMinor,
    setAsideMinor: setAsideMinor,
  );
}

Remittance remittance({
  required String sentOn,
  int sent = 10000,
  int fee = 1500,
  int received = 302500,
  RemittanceStatus status = RemittanceStatus.sent,
  int id = 1,
}) {
  return Remittance(
    id: id,
    receiverName: 'Home',
    amountSentMinor: sent,
    feeMinor: fee,
    exchangeRateMicro: 30250000,
    amountReceivedMinor: received,
    method: RemittanceMethod.exchangeHouse,
    status: status,
    sentOn: sentOn,
    accountId: 1,
    accountName: 'Cash',
    transactionId: id,
  );
}

void main() {
  group('greeting and header date', () {
    test('greeting follows the time of day', () {
      expect(DashboardStats.greetingForHour(4), 'Good night');
      expect(DashboardStats.greetingForHour(5), 'Good morning');
      expect(DashboardStats.greetingForHour(11), 'Good morning');
      expect(DashboardStats.greetingForHour(12), 'Good afternoon');
      expect(DashboardStats.greetingForHour(16), 'Good afternoon');
      expect(DashboardStats.greetingForHour(17), 'Good evening');
      expect(DashboardStats.greetingForHour(21), 'Good evening');
      expect(DashboardStats.greetingForHour(22), 'Good night');
      expect(DashboardStats.greetingForHour(0), 'Good night');
    });

    test('header date shows weekday, day, month, year', () {
      // 20 Dec 2026 is a Sunday.
      expect(
        DashboardStats.headerDate(DateTime(2026, 12, 20)),
        'Sunday, 20 Dec 2026',
      );
    });
  });

  group('balancesByCurrency', () {
    test('empty accounts give no currency rows', () {
      expect(DashboardStats.balancesByCurrency(const []), isEmpty);
    });

    test('archived accounts are excluded', () {
      final result = DashboardStats.balancesByCurrency([
        account('Cash', 50000, id: 1),
        account('Old wallet', 99900, archived: true, id: 2),
      ]);
      expect(result, hasLength(1));
      expect(result.first.totalMinor, 50000);
      expect(result.first.accounts, hasLength(1));
    });

    test('currencies are never added together; QAR first', () {
      final result = DashboardStats.balancesByCurrency([
        account('BDT bank', 500000, currency: 'BDT', id: 1),
        account('Cash', 30000, setAsideMinor: 5000, id: 2),
        account('Bank', 70000, id: 3),
      ]);
      expect(result.map((r) => r.currency), ['QAR', 'BDT']);
      expect(result.first.totalMinor, 100000);
      expect(result.first.setAsideMinor, 5000);
      expect(result.first.availableMinor, 95000);
      expect(result.last.totalMinor, 500000);
    });
  });

  group('monthTotals', () {
    const today = '2026-12-20';

    test('empty data is zero and empty', () {
      final totals = DashboardStats.monthTotals(const [], '2026-12', today);
      expect(totals.incomeMinor, 0);
      expect(totals.expenseMinor, 0);
      expect(totals.netMinor, 0);
      expect(totals.isEmpty, isTrue);
      expect(totals.incomeFraction, 0);
      expect(totals.expenseFraction, 0);
    });

    test('transfers, other months and future dates are excluded', () {
      final totals = DashboardStats.monthTotals(
        [
          tx(TransactionType.income, 300000, '2026-12-01', id: 1),
          tx(TransactionType.expense, 50000, '2026-12-10', id: 2),
          tx(TransactionType.transfer, 200000, '2026-12-11', id: 3),
          tx(TransactionType.expense, 99900, '2026-11-30', id: 4),
          tx(TransactionType.expense, 88800, '2026-12-25', id: 5), // future
        ],
        '2026-12',
        today,
      );
      expect(totals.incomeMinor, 300000);
      expect(totals.expenseMinor, 50000);
      expect(totals.netMinor, 250000);
      expect(totals.incomeFraction, 1.0);
      expect(totals.expenseFraction, closeTo(1 / 6, 0.001));
    });

    test('a remittance expense counts once, as a normal expense', () {
      // Saving a remittance creates ONE expense (sent + fee). The
      // dashboard reads transactions only, so it can never double count.
      final totals = DashboardStats.monthTotals(
        [
          tx(TransactionType.income, 300000, '2026-12-01', id: 1),
          tx(
            TransactionType.expense,
            11500,
            '2026-12-15',
            category: 'Remittance',
            id: 2,
          ),
        ],
        '2026-12',
        today,
      );
      expect(totals.expenseMinor, 11500);
    });
  });

  group('monthlySeries', () {
    test('six months ending this month, zero months kept', () {
      final series = DashboardStats.monthlySeries([
        tx(TransactionType.income, 300000, '2026-12-01', id: 1),
        tx(TransactionType.expense, 40000, '2026-10-05', id: 2),
        tx(TransactionType.transfer, 90000, '2026-12-02', id: 3),
        tx(TransactionType.expense, 70000, '2026-12-31', id: 4), // future
      ], '2026-12-20');
      expect(series, hasLength(6));
      expect(series.map((m) => m.monthKey), [
        '2026-07',
        '2026-08',
        '2026-09',
        '2026-10',
        '2026-11',
        '2026-12',
      ]);
      expect(series[3].expenseMinor, 40000); // October
      expect(series[4].incomeMinor, 0); // November: kept as zero
      expect(series.last.incomeMinor, 300000);
      expect(series.last.expenseMinor, 0); // future expense not counted
      expect(series.last.isCurrentMonth, isTrue);
      expect(series.first.isCurrentMonth, isFalse);
    });

    test('series crosses the year boundary', () {
      final series = DashboardStats.monthlySeries(const [], '2027-02-10');
      expect(series.first.monthKey, '2026-09');
      expect(series.last.monthKey, '2027-02');
      expect(series.last.label, 'Feb');
      expect(series.every((m) => m.maxMinor == 0), isTrue);
    });
  });

  group('categoryShares', () {
    const today = '2026-12-20';

    test('no spending gives no rows', () {
      expect(
        DashboardStats.categoryShares(const [], '2026-12', today),
        isEmpty,
      );
      expect(
        DashboardStats.categoryShares(
          [tx(TransactionType.income, 10000, '2026-12-01')],
          '2026-12',
          today,
        ),
        isEmpty,
      );
    });

    test('largest first with percent of all spending', () {
      final shares = DashboardStats.categoryShares(
        [
          tx(
            TransactionType.expense,
            30000,
            '2026-12-02',
            category: 'Food',
            id: 1,
          ),
          tx(
            TransactionType.expense,
            10000,
            '2026-12-03',
            category: 'Food',
            id: 2,
          ),
          tx(
            TransactionType.expense,
            40000,
            '2026-12-04',
            category: 'Rent',
            id: 3,
          ),
          tx(TransactionType.expense, 20000, '2026-12-05', id: 4),
          tx(TransactionType.transfer, 50000, '2026-12-06', id: 5),
          tx(
            TransactionType.expense,
            99000,
            '2026-12-28',
            category: 'Food',
            id: 6,
          ), // future
        ],
        '2026-12',
        today,
      );
      expect(shares.map((s) => s.categoryName), [
        'Food',
        'Rent',
        'Uncategorised',
      ]);
      expect(shares.first.amountMinor, 40000);
      expect(shares.first.percent, 40);
      expect(shares.first.fractionOfTop, 1.0);
      expect(shares[1].percent, 40);
      expect(shares[2].percent, 20);
      expect(shares[2].fractionOfTop, 0.5);
    });

    test('limit keeps the top rows but percent is of everything', () {
      final shares = DashboardStats.categoryShares(
        [
          for (var i = 0; i < 7; i++)
            tx(
              TransactionType.expense,
              10000,
              '2026-12-0${i + 1}',
              category: 'Cat$i',
              id: i,
            ),
        ],
        '2026-12',
        today,
      );
      expect(shares, hasLength(5));
      expect(shares.first.percent, 14); // 10000 of 70000
    });
  });

  group('topBudgets and topGoals', () {
    Budget budget(String name, int limit, int spent, int id) => Budget(
      id: id,
      categoryId: id,
      categoryName: name,
      categoryArchived: false,
      month: BudgetMonth(2026, 12),
      amountMinor: limit,
      spentMinor: spent,
    );

    test('budgets closest to the limit first, over-budget on top', () {
      final top = DashboardStats.topBudgets([
        budget('Food', 100000, 50000, 1),
        budget('Rent', 100000, 120000, 2),
        budget('Travel', 100000, 90000, 3),
        budget('Other', 100000, 10000, 4),
      ]);
      expect(top.map((b) => b.categoryName), ['Rent', 'Travel', 'Food']);
      expect(top.first.isOver, isTrue);
      expect(top.first.percentUsed, 120);
    });

    SavingsGoal goal(
      String name,
      int target,
      int saved, {
      String? targetDate,
      bool archived = false,
      int id = 1,
    }) => SavingsGoal(
      id: id,
      name: name,
      targetMinor: target,
      savedMinor: saved,
      targetDate: targetDate,
      isArchived: archived,
    );

    test('active goals only, nearest deadline first', () {
      final top = DashboardStats.topGoals([
        goal('No deadline', 100000, 10000, id: 1),
        goal('Later', 100000, 10000, targetDate: '2027-06-01', id: 2),
        goal('Soon', 100000, 25000, targetDate: '2027-01-15', id: 3),
        goal('Done', 100000, 100000, targetDate: '2026-12-01', id: 4),
        goal(
          'Archived',
          100000,
          0,
          targetDate: '2026-12-01',
          archived: true,
          id: 5,
        ),
      ]);
      expect(top.map((g) => g.name), ['Soon', 'Later', 'No deadline']);
      expect(top.first.percent, 25);
      expect(top.first.progress, 0.25);
    });

    test('empty inputs stay empty', () {
      expect(DashboardStats.topBudgets(const []), isEmpty);
      expect(DashboardStats.topGoals(const []), isEmpty);
    });
  });

  group('remittanceMonth', () {
    test('only this month\'s sends, fees separate, pending counted', () {
      final month = DashboardStats.remittanceMonth(
        [
          remittance(sentOn: '2026-12-05', id: 1),
          remittance(
            sentOn: '2026-12-15',
            sent: 20000,
            fee: 2000,
            received: 605000,
            status: RemittanceStatus.received,
            id: 2,
          ),
          remittance(sentOn: '2026-11-20', id: 3),
        ],
        '2026-12',
        '2026-12-20',
      );
      expect(month.count, 2);
      expect(month.sentMinor, 30000);
      expect(month.feeMinor, 3500);
      expect(month.receivedMinor, 605000); // pending one not counted yet
      expect(month.pendingCount, 1);
      expect(month.isEmpty, isFalse);
    });

    test('no remittances is an honest empty month', () {
      final month = DashboardStats.remittanceMonth(
        const [],
        '2026-12',
        '2026-12-20',
      );
      expect(month.count, 0);
      expect(month.isEmpty, isTrue);
    });
  });
}
