import '../../../core/utils/app_dates.dart';
import '../../finance/domain/account.dart';
import '../../finance/domain/budget.dart';
import '../../finance/domain/finance_transaction.dart';
import '../../finance/domain/remittance.dart';
import '../../finance/domain/savings_goal.dart';
import '../../finance/domain/transaction_type.dart';

/// Pure aggregation for the home dashboard: turns the already-loaded
/// accounts / transactions / budgets / goals / remittances into the
/// numbers the cards draw. No database, no widgets, nothing stored.
///
/// Rules that match the rest of the app:
/// - Transfers are never income or expense.
/// - Future-dated transactions are not counted yet (reports do the same).
/// - A remittance's money out is its ONE linked expense transaction, so
///   it is counted once as an expense here; the remittance card only
///   reads the remittance records for its own totals.
/// - Archived accounts never count in the balance (the accounts provider
///   already returns active accounts only; this filters again so the
///   rule holds for any caller).
/// - Different currencies are never added together.
class DashboardStats {
  DashboardStats._();

  static const List<String> _monthShort = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _weekdayNames = [
    'Monday',
    'Tuesday',
    'Wednesday',
    'Thursday',
    'Friday',
    'Saturday',
    'Sunday',
  ];

  /// "Good morning" / "Good afternoon" / "Good evening" / "Good night"
  /// for a 24-hour clock hour (0-23). Duty starts at 5am, so the early
  /// hours before that are still "night".
  static String greetingForHour(int hour, {bool bangla = false}) {
    if (hour >= 5 && hour < 12) return bangla ? 'শুভ সকাল' : 'Good morning';
    if (hour >= 12 && hour < 17) return bangla ? 'শুভ দুপুর' : 'Good afternoon';
    if (hour >= 17 && hour < 22) return bangla ? 'শুভ সন্ধ্যা' : 'Good evening';
    return bangla ? 'শুভ রাত্রি' : 'Good night';
  }

  /// "Sunday, 20 Dec 2026" for the header.
  static String headerDate(DateTime date, {bool bangla = false}) {
    const banglaWeekdays = [
      'সোমবার',
      'মঙ্গলবার',
      'বুধবার',
      'বৃহস্পতিবার',
      'শুক্রবার',
      'শনিবার',
      'রবিবার',
    ];
    const banglaMonths = [
      'জানু',
      'ফেব্রু',
      'মার্চ',
      'এপ্রিল',
      'মে',
      'জুন',
      'জুলাই',
      'আগস্ট',
      'সেপ্টে',
      'অক্টো',
      'নভে',
      'ডিসে',
    ];
    if (bangla) {
      return '${banglaWeekdays[date.weekday - 1]}, '
          '${date.day} ${banglaMonths[date.month - 1]} ${date.year}';
    }
    return '${_weekdayNames[date.weekday - 1]}, '
        '${date.day} ${_monthShort[date.month - 1]} ${date.year}';
  }

  /// Balance per currency, active accounts only. QAR (the app currency)
  /// comes first, then the rest by total, largest first.
  static List<CurrencyBalance> balancesByCurrency(
    List<AccountWithBalance> accounts,
  ) {
    final byCurrency = <String, List<AccountWithBalance>>{};
    for (final item in accounts) {
      if (item.account.isArchived) continue;
      byCurrency.putIfAbsent(item.account.currencyCode, () => []).add(item);
    }
    final result = [
      for (final entry in byCurrency.entries)
        CurrencyBalance(
          currency: entry.key,
          totalMinor: entry.value.fold<int>(
            0,
            (sum, a) => sum + a.balanceMinor,
          ),
          setAsideMinor: entry.value.fold<int>(
            0,
            (sum, a) => sum + a.setAsideMinor,
          ),
          accounts: entry.value,
        ),
    ];
    result.sort((a, b) {
      if (a.currency == 'QAR' && b.currency != 'QAR') return -1;
      if (b.currency == 'QAR' && a.currency != 'QAR') return 1;
      return b.totalMinor.compareTo(a.totalMinor);
    });
    return result;
  }

  /// Income / expense / net for one month ('YYYY-MM'), counted up to
  /// [today] ('YYYY-MM-DD'). Transfers and future dates are excluded.
  static MonthTotals monthTotals(
    List<FinanceTransaction> transactions,
    String monthKey,
    String today,
  ) {
    var income = 0;
    var expense = 0;
    for (final item in transactions) {
      final date = AppDates.toDb(item.occurredOn);
      if (!date.startsWith(monthKey) || date.compareTo(today) > 0) continue;
      switch (item.type) {
        case TransactionType.income:
          income += item.amountMinor;
        case TransactionType.expense:
          expense += item.amountMinor;
        case TransactionType.transfer:
        case TransactionType.loanOut:
        case TransactionType.loanIn:
        case TransactionType.adjustmentIn:
        case TransactionType.adjustmentOut:
          // Transfers, Dena-Paona and Cash milano movements are
          // not income/expense.
          break;
      }
    }
    return MonthTotals(incomeMinor: income, expenseMinor: expense);
  }

  /// The last [months] months ending with the month of [today], oldest
  /// first, for the mini bar chart. Months with no data are zero, never
  /// skipped, so the chart always has the same shape.
  static List<MonthBar> monthlySeries(
    List<FinanceTransaction> transactions,
    String today, {
    int months = 6,
  }) {
    final now = AppDates.fromDb(today);
    final result = <MonthBar>[];
    for (var i = months - 1; i >= 0; i--) {
      final month = DateTime(now.year, now.month - i);
      final key =
          '${month.year.toString().padLeft(4, '0')}-'
          '${month.month.toString().padLeft(2, '0')}';
      final totals = monthTotals(transactions, key, today);
      result.add(
        MonthBar(
          monthKey: key,
          label: _monthShort[month.month - 1],
          incomeMinor: totals.incomeMinor,
          expenseMinor: totals.expenseMinor,
          isCurrentMonth: i == 0,
        ),
      );
    }
    return result;
  }

  /// Where this month's spending went: expense totals per category,
  /// largest first, at most [limit] rows. [CategoryShare.percent] is the
  /// whole percent of ALL spending this month (not just the shown rows).
  static List<CategoryShare> categoryShares(
    List<FinanceTransaction> transactions,
    String monthKey,
    String today, {
    int limit = 5,
  }) {
    final byName = <String, int>{};
    var total = 0;
    for (final item in transactions) {
      if (item.type != TransactionType.expense) continue;
      final date = AppDates.toDb(item.occurredOn);
      if (!date.startsWith(monthKey) || date.compareTo(today) > 0) continue;
      final name = item.categoryName ?? 'Uncategorised';
      byName[name] = (byName[name] ?? 0) + item.amountMinor;
      total += item.amountMinor;
    }
    if (total <= 0) return const [];
    final sorted = byName.entries.toList()
      ..sort((a, b) {
        final byAmount = b.value.compareTo(a.value);
        return byAmount != 0
            ? byAmount
            : a.key.toLowerCase().compareTo(b.key.toLowerCase());
      });
    return [
      for (final entry in sorted.take(limit))
        CategoryShare(
          categoryName: entry.key,
          amountMinor: entry.value,
          percent: (entry.value * 100) ~/ total,
          fractionOfTop: entry.value / sorted.first.value,
        ),
    ];
  }

  /// Budgets closest to (or past) their limit first, at most [limit].
  static List<Budget> topBudgets(List<Budget> budgets, {int limit = 3}) {
    final sorted = [...budgets]
      ..sort((a, b) {
        final byPercent = b.percentUsed.compareTo(a.percentUsed);
        return byPercent != 0
            ? byPercent
            : a.categoryName.toLowerCase().compareTo(
                b.categoryName.toLowerCase(),
              );
      });
    return sorted.take(limit).toList();
  }

  /// Active (not archived, not completed) savings goals, nearest
  /// deadline first and no-deadline goals last, at most [limit].
  static List<SavingsGoal> topGoals(List<SavingsGoal> goals, {int limit = 3}) {
    final active =
        goals.where((goal) => !goal.isArchived && !goal.isCompleted).toList()
          ..sort((a, b) {
            final aDate = a.targetDate;
            final bDate = b.targetDate;
            if (aDate == null && bDate != null) return 1;
            if (aDate != null && bDate == null) return -1;
            if (aDate != null && bDate != null) {
              final byDate = aDate.compareTo(bDate);
              if (byDate != 0) return byDate;
            }
            return a.name.toLowerCase().compareTo(b.name.toLowerCase());
          });
    return active.take(limit).toList();
  }

  /// Remittances SENT in one month ('YYYY-MM'): how many, QAR sent
  /// (fees excluded, like the Remittances screen), fees, BDT received
  /// at home for those sends, and how many are still marked "sent"
  /// (not yet received).
  static RemittanceMonth remittanceMonth(
    List<Remittance> remittances,
    String monthKey,
    String today,
  ) {
    var count = 0;
    var sent = 0;
    var fees = 0;
    var received = 0;
    var pending = 0;
    for (final item in remittances) {
      if (!item.sentOn.startsWith(monthKey)) continue;
      // Future-dated sends have not moved money yet (same rule as
      // balances and the remittance summary).
      if (item.sentOn.compareTo(today) > 0) continue;
      count++;
      sent += item.amountSentMinor;
      fees += item.feeMinor;
      if (item.isReceived) {
        received += item.amountReceivedMinor;
      } else {
        pending++;
      }
    }
    return RemittanceMonth(
      count: count,
      sentMinor: sent,
      feeMinor: fees,
      receivedMinor: received,
      pendingCount: pending,
    );
  }
}

/// All active accounts of one currency, added up.
class CurrencyBalance {
  const CurrencyBalance({
    required this.currency,
    required this.totalMinor,
    required this.setAsideMinor,
    required this.accounts,
  });

  final String currency;
  final int totalMinor;

  /// Part of the total earmarked for savings goals (still inside it).
  final int setAsideMinor;
  final List<AccountWithBalance> accounts;

  int get availableMinor => totalMinor - setAsideMinor;
}

/// One month's money in and out.
class MonthTotals {
  const MonthTotals({required this.incomeMinor, required this.expenseMinor});

  final int incomeMinor;
  final int expenseMinor;

  int get netMinor => incomeMinor - expenseMinor;
  bool get isEmpty => incomeMinor == 0 && expenseMinor == 0;

  /// 0.0-1.0 bar lengths relative to the larger side, so the paired
  /// bars are honestly proportional.
  double get incomeFraction {
    final max = incomeMinor > expenseMinor ? incomeMinor : expenseMinor;
    return max <= 0 ? 0 : incomeMinor / max;
  }

  double get expenseFraction {
    final max = incomeMinor > expenseMinor ? incomeMinor : expenseMinor;
    return max <= 0 ? 0 : expenseMinor / max;
  }
}

/// One month in the 6-month mini chart.
class MonthBar {
  const MonthBar({
    required this.monthKey,
    required this.label,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.isCurrentMonth,
  });

  final String monthKey;

  /// Short month name, e.g. "Dec".
  final String label;
  final int incomeMinor;
  final int expenseMinor;
  final bool isCurrentMonth;

  int get maxMinor => incomeMinor > expenseMinor ? incomeMinor : expenseMinor;
}

/// One spending category's share of the month.
class CategoryShare {
  const CategoryShare({
    required this.categoryName,
    required this.amountMinor,
    required this.percent,
    required this.fractionOfTop,
  });

  final String categoryName;
  final int amountMinor;

  /// Whole percent of all spending this month.
  final int percent;

  /// Bar length relative to the biggest category (1.0 for the top row).
  final double fractionOfTop;
}

/// One month of remittances sent home.
class RemittanceMonth {
  const RemittanceMonth({
    required this.count,
    required this.sentMinor,
    required this.feeMinor,
    required this.receivedMinor,
    required this.pendingCount,
  });

  final int count;

  /// QAR sent, fees excluded.
  final int sentMinor;
  final int feeMinor;

  /// BDT received at home for this month's sends.
  final int receivedMinor;

  /// Still marked "sent", not yet "received".
  final int pendingCount;

  bool get isEmpty => count == 0;
}
