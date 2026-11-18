import '../../../../core/utils/app_dates.dart';
import '../../domain/budget_month.dart';
import 'finance_report_provider.dart';

/// The months the Finance Dashboard looks at, worked out from "now".
/// The numbers themselves come from the existing providers (reports,
/// budgets, savings, accounts, transactions). Nothing new is stored.
class DashboardPeriod {
  const DashboardPeriod({
    required this.thisMonth,
    required this.lastMonth,
    required this.budgetMonth,
  });

  /// The whole current month. Reports only count up to today.
  final DateRange thisMonth;
  final DateRange lastMonth;
  final BudgetMonth budgetMonth;

  String get label => budgetMonth.label;

  factory DashboardPeriod.at(DateTime now) {
    final first = DateTime(now.year, now.month, 1);
    final last = DateTime(now.year, now.month + 1, 0);
    final prevFirst = DateTime(now.year, now.month - 1, 1);
    final prevLast = DateTime(now.year, now.month, 0);
    return DashboardPeriod(
      thisMonth: DateRange(start: first, end: last),
      lastMonth: DateRange(start: prevFirst, end: prevLast),
      budgetMonth: BudgetMonth.fromDate(now),
    );
  }

  /// Today as 'YYYY-MM-DD'.
  static String get today => AppDates.today();
}
