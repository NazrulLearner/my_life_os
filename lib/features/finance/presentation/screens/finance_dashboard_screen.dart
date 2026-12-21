import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/finance_insights.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/savings_plan.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/budget_provider.dart';
import '../providers/finance_dashboard_provider.dart';
import '../providers/finance_report_provider.dart';
import '../providers/savings_provider.dart';
import '../providers/transaction_provider.dart';
import '../widgets/dashboard/balance_card.dart';
import '../widgets/dashboard/budget_summary_card.dart';
import '../widgets/dashboard/dashboard_section.dart';
import '../widgets/dashboard/income_sources_card.dart';
import '../widgets/dashboard/insights_card.dart';
import '../widgets/dashboard/month_summary_card.dart';
import '../widgets/dashboard/recent_transactions_card.dart';
import '../widgets/dashboard/savings_overview_card.dart';
import '../widgets/dashboard/shortcut_row.dart';

/// The Finance tab: an overview of everything in Finance, with shortcuts
/// to each part. It only READS data through the existing providers.
class FinanceDashboardScreen extends ConsumerStatefulWidget {
  const FinanceDashboardScreen({super.key});

  @override
  ConsumerState<FinanceDashboardScreen> createState() =>
      _FinanceDashboardScreenState();
}

class _FinanceDashboardScreenState extends ConsumerState<FinanceDashboardScreen>
    with WidgetsBindingObserver {
  static const double _wideBreakpoint = 720;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Back from another app (maybe after midnight): recalculate the month.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _invalidateAll();
      setState(() {});
    }
  }

  /// Reloads everything the dashboard shows. Some providers forget their
  /// data when no screen watches them, others do not, so we refresh them all
  /// after anything that could have changed a number.
  void _invalidateAll() {
    ref.invalidate(accountsProvider);
    ref.invalidate(transactionsProvider);
    ref.invalidate(financeReportProvider);
    ref.invalidate(budgetSummaryProvider);
    ref.invalidate(savingsGoalsProvider);
  }

  Future<void> _refresh() async {
    _invalidateAll();
    try {
      await Future.wait([
        ref.read(accountsProvider.future),
        ref.read(transactionsProvider.future),
      ]);
    } catch (_) {
      // Each card shows its own error message.
    }
  }

  /// Opens a screen, and refreshes the numbers when the person comes back.
  Future<void> _open(String route, {Object? extra}) async {
    await context.push(route, extra: extra);
    if (mounted) _invalidateAll();
  }

  @override
  Widget build(BuildContext context) {
    final period = DashboardPeriod.at(DateTime.now());
    final accounts = ref.watch(accountsProvider);
    final report = ref.watch(financeReportProvider(period.thisMonth));
    final lastReport = ref.watch(financeReportProvider(period.lastMonth));
    final budget = ref.watch(budgetSummaryProvider(period.budgetMonth));
    final goals = ref.watch(savingsGoalsProvider);
    final transactions = ref.watch(transactionsProvider);

    final savingsSummary = goals.value == null
        ? null
        : SavingsSummary.from(goals.value!, AppDates.today());

    final hero = AsyncBody(
      value: accounts,
      action: 'load your accounts',
      onRetry: () => ref.invalidate(accountsProvider),
      builder: (list) => BalanceCard(
        accounts: list,
        onOpenAccounts: () => _open(AppRoutes.accounts),
        onAddAccount: () => _open(AppRoutes.accountForm),
        onQuickAdd: (TransactionType type) =>
            _open(AppRoutes.transactionForm, extra: type),
      ),
    );

    final shortcuts = ShortcutRow(
      items: [
        DashboardShortcut(
          Icons.account_balance_wallet_outlined,
          'Accounts',
          () => _open(AppRoutes.accounts),
        ),
        DashboardShortcut(
          Icons.receipt_long_outlined,
          'Transactions',
          () => _open(AppRoutes.transactions),
        ),
        DashboardShortcut(
          Icons.savings_outlined,
          'Budgets',
          () => _open(AppRoutes.budgets),
        ),
        DashboardShortcut(
          Icons.flag_outlined,
          'Savings',
          () => _open(AppRoutes.savingsGoals),
        ),
        DashboardShortcut(
          Icons.bar_chart_outlined,
          'Reports',
          () => _open(AppRoutes.financeReports),
        ),
        DashboardShortcut(
          Icons.calendar_month_outlined,
          'Monthly',
          () => _open(AppRoutes.monthlyReport),
        ),
        DashboardShortcut(
          Icons.send_outlined,
          'Remittance',
          () => _open(AppRoutes.remittances),
        ),
        DashboardShortcut(
          Icons.work_outline,
          'Work',
          () => _open(AppRoutes.work),
        ),
        DashboardShortcut(
          Icons.repeat_outlined,
          'Recurring',
          () => _open(AppRoutes.recurring),
        ),
      ],
    );

    final monthCard = AsyncBody(
      value: report,
      action: 'load this month',
      onRetry: () => ref.invalidate(financeReportProvider),
      builder: (data) => MonthSummaryCard(
        monthLabel: period.label,
        report: data,
        onOpenReports: () => _open(AppRoutes.financeReports),
      ),
    );

    final incomeCard = AsyncBody(
      value: report,
      action: 'load income sources',
      onRetry: () => ref.invalidate(financeReportProvider),
      builder: (data) => IncomeSourcesCard(
        report: data,
        onOpenReports: () => _open(AppRoutes.financeReports),
      ),
    );

    final budgetCard = AsyncBody(
      value: budget,
      action: 'load budgets',
      onRetry: () => ref.invalidate(budgetSummaryProvider),
      builder: (data) => BudgetSummaryCard(
        summary: data,
        onOpen: () => _open(AppRoutes.budgets),
      ),
    );

    final savingsCard = AsyncBody(
      value: goals,
      action: 'load savings goals',
      onRetry: () => ref.invalidate(savingsGoalsProvider),
      builder: (list) => SavingsOverviewCard(
        summary: SavingsSummary.from(list, AppDates.today()),
        onOpen: () => _open(AppRoutes.savingsGoals),
      ),
    );

    final recentCard = AsyncBody(
      value: transactions,
      action: 'load transactions',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) {
        final recent = FinanceInsights.recent(list, AppDates.today());
        return RecentTransactionsCard(
          recent: recent.recent,
          upcomingCount: recent.upcomingCount,
          onOpenAll: () => _open(AppRoutes.transactions),
          onOpenTransaction: (FinanceTransaction item) =>
              _open(AppRoutes.transactionForm, extra: item),
          onAdd: () => _open(AppRoutes.transactionForm),
        );
      },
    );

    // Insights need the month report; the other inputs are optional.
    final insightsCard = report.value == null
        ? const SizedBox.shrink()
        : InsightsCard(
            insights: FinanceInsights.build(
              report: report.value!,
              previousReport: lastReport.value,
              budget: budget.value,
              savings: savingsSummary,
            ),
          );

    return Scaffold(
      appBar: AppBar(title: const Text('Finance')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= _wideBreakpoint;
            const gap = SizedBox(height: 16);

            final Widget cards = wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            monthCard,
                            gap,
                            incomeCard,
                            gap,
                            savingsCard,
                          ],
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          children: [
                            budgetCard,
                            gap,
                            recentCard,
                            gap,
                            insightsCard,
                          ],
                        ),
                      ),
                    ],
                  )
                : Column(
                    children: [
                      monthCard,
                      gap,
                      incomeCard,
                      gap,
                      budgetCard,
                      gap,
                      savingsCard,
                      gap,
                      recentCard,
                      gap,
                      insightsCard,
                    ],
                  );

            return ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(children: [hero, gap, shortcuts, gap, cards]),
                  ),
                ),
              ],
            );
          },
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(AppRoutes.transactionForm),
        icon: const Icon(Icons.add),
        label: const Text('Add transaction'),
      ),
    );
  }
}
