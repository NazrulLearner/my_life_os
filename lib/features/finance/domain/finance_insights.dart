import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import 'budget.dart';
import 'finance_report.dart';
import 'finance_transaction.dart';
import 'savings_plan.dart';

/// How an insight should look: neutral, good news, or needs attention.
enum InsightTone { info, good, warning }

class FinanceInsight {
  const FinanceInsight(this.tone, this.text);

  final InsightTone tone;
  final String text;
}

/// Turns numbers that are already loaded into a few short sentences.
/// Pure Dart: no database, no widgets. Nothing here is saved anywhere.
class FinanceInsights {
  FinanceInsights._();

  /// The saved-money share of income, as a whole percent, or null when there
  /// was no income. Negative when spending is above income.
  static int? savingRatePercent(int incomeMinor, int expenseMinor) {
    if (incomeMinor <= 0) return null;
    return ((incomeMinor - expenseMinor) * 100) ~/ incomeMinor;
  }

  /// Whole percent of [part] in [total] (0 when there is no total).
  static int sharePercent(int part, int total) {
    if (total <= 0) return 0;
    return (part * 100) ~/ total;
  }

  /// The latest [limit] transactions that have already happened, newest
  /// first, and how many future-dated ones are waiting.
  /// [transactions] must already be sorted newest first (as the repository
  /// returns them). [today] is 'YYYY-MM-DD'.
  static ({List<FinanceTransaction> recent, int upcomingCount}) recent(
    List<FinanceTransaction> transactions,
    String today, {
    int limit = 5,
  }) {
    final past = <FinanceTransaction>[];
    var upcoming = 0;
    for (final item in transactions) {
      final date = AppDates.toDb(item.occurredOn);
      if (date.compareTo(today) > 0) {
        upcoming++;
      } else if (past.length < limit) {
        past.add(item);
      }
    }
    return (recent: past, upcomingCount: upcoming);
  }

  /// Builds the insight lines. Every input except [report] may be null
  /// (still loading, or failed): that insight is simply left out.
  static List<FinanceInsight> build({
    required FinanceReport report,
    FinanceReport? previousReport,
    BudgetSummary? budget,
    SavingsSummary? savings,
  }) {
    final lines = <FinanceInsight>[];

    // 1. Where the money went.
    if (report.expenseMinor > 0 && report.expenseByCategory.isNotEmpty) {
      final top = report.expenseByCategory.first;
      final share = sharePercent(top.amountMinor, report.expenseMinor);
      lines.add(FinanceInsight(
        InsightTone.info,
        'Top expense: ${top.categoryName}, ${Money.format(top.amountMinor)} '
        '($share% of spending).',
      ));
    }

    // 2. How much of the income was kept.
    final rate = savingRatePercent(report.incomeMinor, report.expenseMinor);
    if (rate != null) {
      if (rate >= 0) {
        lines.add(FinanceInsight(
          rate >= 20 ? InsightTone.good : InsightTone.info,
          'You have kept $rate% of this month\'s income so far.',
        ));
      } else {
        lines.add(FinanceInsight(
          InsightTone.warning,
          'Spending is ${Money.format(report.expenseMinor - report.incomeMinor)} '
          'above income this month.',
        ));
      }
    } else if (report.expenseMinor > 0) {
      lines.add(const FinanceInsight(
        InsightTone.info,
        'No income recorded yet this month.',
      ));
    }

    // 3. Compared with last month (this month is still in progress, so the
    // sentence gives both numbers instead of a misleading percentage).
    if (previousReport != null && previousReport.expenseMinor > 0) {
      lines.add(FinanceInsight(
        InsightTone.info,
        'Last month you spent ${Money.format(previousReport.expenseMinor)} '
        'in total. This month so far: ${Money.format(report.expenseMinor)}.',
      ));
    }

    // 4. Budgets.
    if (budget != null && budget.budgets.isNotEmpty) {
      final over = budget.budgets.where((b) => b.isOver).toList();
      if (over.isNotEmpty) {
        final names = over.take(2).map((b) => b.categoryName).join(', ');
        final more = over.length > 2 ? ' and ${over.length - 2} more' : '';
        lines.add(FinanceInsight(
          InsightTone.warning,
          over.length == 1
              ? 'Over budget: $names.'
              : '${over.length} budgets are over: $names$more.',
        ));
      } else {
        lines.add(FinanceInsight(
          InsightTone.good,
          budget.budgets.length == 1
              ? 'Your budget is on track.'
              : 'All ${budget.budgets.length} budgets are on track.',
        ));
      }
    }

    // 5. Savings goals.
    if (savings != null && savings.active.isNotEmpty) {
      if (savings.overdueCount > 0) {
        lines.add(FinanceInsight(
          InsightTone.warning,
          savings.overdueCount == 1
              ? '1 savings goal is past its deadline.'
              : '${savings.overdueCount} savings goals are past their deadline.',
        ));
      }
      if (savings.combinedDailyMinor > 0) {
        lines.add(FinanceInsight(
          InsightTone.info,
          'Save ${Money.format(savings.combinedDailyMinor)} a day to reach '
          'your goals on time.',
        ));
      }
    }

    return lines;
  }
}
