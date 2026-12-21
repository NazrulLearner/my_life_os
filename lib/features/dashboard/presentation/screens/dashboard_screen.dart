import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/domain/budget_month.dart';
import '../../../finance/domain/finance_insights.dart';
import '../../../finance/domain/finance_transaction.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../../finance/presentation/providers/budget_provider.dart';
import '../../../finance/presentation/providers/remittance_provider.dart';
import '../../../finance/presentation/providers/savings_provider.dart';
import '../../../finance/presentation/providers/transaction_provider.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../../finance/presentation/widgets/dashboard/recent_transactions_card.dart';
import '../../../finance/presentation/widgets/dashboard/shortcut_row.dart';
import '../../../planner/presentation/providers/task_provider.dart';
import '../../../recurring/domain/recurring.dart';
import '../../../recurring/presentation/providers/recurring_provider.dart';
import '../../../work/domain/work_entry.dart';
import '../../../work/presentation/providers/work_provider.dart';
import '../../domain/dashboard_stats.dart';
import '../widgets/balance_hero_card.dart';
import '../widgets/home_recurring_card.dart';
import '../widgets/home_work_card.dart';
import '../widgets/month_overview_card.dart';
import '../widgets/progress_cards.dart';
import '../widgets/today_tasks_card.dart';

/// Home: the main data of daily life on one scrollable screen —
/// balance, quick actions, today's tasks, this month's money in/out
/// with a 6-month chart, spending by category, budgets and savings
/// progress (when they exist), remittances sent home, and recent
/// transactions. Every number is real data from the existing
/// providers; nothing is stored here.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with WidgetsBindingObserver {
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

  // Back from another app (maybe after midnight): recalculate the day.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _invalidateAll();
      setState(() {});
    }
  }

  void _invalidateAll() {
    ref.invalidate(accountsProvider);
    ref.invalidate(transactionsProvider);
    ref.invalidate(budgetSummaryProvider);
    ref.invalidate(savingsGoalsProvider);
    ref.invalidate(remittancesProvider);
    ref.invalidate(tasksProvider);
    ref.invalidate(workEntriesProvider);
    ref.invalidate(recurringOverviewProvider);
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

  /// Opens a screen, and refreshes the numbers when the person returns.
  Future<void> _open(String route, {Object? extra}) async {
    await context.push(route, extra: extra);
    if (mounted) _invalidateAll();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final today = AppDates.today();
    final monthKey = today.substring(0, 7);
    final monthLabel = BudgetMonth.fromDate(now).label;

    final accounts = ref.watch(accountsProvider);
    final transactions = ref.watch(transactionsProvider);
    final budget = ref.watch(budgetSummaryProvider(BudgetMonth.fromDate(now)));
    final goals = ref.watch(savingsGoalsProvider);
    final remittances = ref.watch(remittancesProvider);
    final workEntries = ref.watch(workEntriesProvider);
    final recurring = ref.watch(recurringOverviewProvider);

    const gap = SizedBox(height: 16);

    final hero = AsyncBody(
      value: accounts,
      action: 'load your accounts',
      onRetry: () => ref.invalidate(accountsProvider),
      builder: (list) => BalanceHeroCard(
        balances: DashboardStats.balancesByCurrency(list),
        onOpenAccounts: () => _open(AppRoutes.accounts),
        onAddAccount: () => _open(AppRoutes.accountForm),
      ),
    );

    final quickActions = ShortcutRow(
      items: [
        DashboardShortcut(
          Icons.arrow_upward,
          'Expense',
          () =>
              _open(AppRoutes.transactionForm, extra: TransactionType.expense),
        ),
        DashboardShortcut(
          Icons.arrow_downward,
          'Income',
          () => _open(AppRoutes.transactionForm, extra: TransactionType.income),
        ),
        DashboardShortcut(
          Icons.add_task_outlined,
          'Task',
          () => _open(AppRoutes.taskForm),
        ),
        DashboardShortcut(
          Icons.send_outlined,
          'Remittance',
          () => _open(AppRoutes.remittanceForm),
        ),
        DashboardShortcut(
          Icons.backup_outlined,
          'Backup',
          () => _open(AppRoutes.backup),
        ),
      ],
    );

    final monthCard = AsyncBody(
      value: transactions,
      action: 'load this month',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) => MonthOverviewCard(
        monthLabel: monthLabel,
        totals: DashboardStats.monthTotals(list, monthKey, today),
        series: DashboardStats.monthlySeries(list, today),
        // The month card opens the month-end report (whole month,
        // share + CSV); the category card keeps Finance reports.
        onOpenReports: () => _open(AppRoutes.monthlyReport),
      ),
    );

    final categoryCard = AsyncBody(
      value: transactions,
      action: 'load spending by category',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) => SpendingByCategoryCard(
        shares: DashboardStats.categoryShares(list, monthKey, today),
        onOpenReports: () => _open(AppRoutes.financeReports),
      ),
    );

    // Budgets and savings appear only when they exist, so a new user
    // is not greeted by empty cards.
    final showBudget = budget.value == null || budget.value!.budgets.isNotEmpty;
    final budgetCard = AsyncBody(
      value: budget,
      action: 'load budgets',
      onRetry: () => ref.invalidate(budgetSummaryProvider),
      builder: (summary) => summary.budgets.isEmpty
          ? const SizedBox.shrink()
          : HomeBudgetsCard(
              summary: summary,
              onOpen: () => _open(AppRoutes.budgets),
            ),
    );

    final showSavings =
        goals.value == null || DashboardStats.topGoals(goals.value!).isNotEmpty;
    final savingsCard = AsyncBody(
      value: goals,
      action: 'load savings goals',
      onRetry: () => ref.invalidate(savingsGoalsProvider),
      builder: (list) {
        final top = DashboardStats.topGoals(list);
        return top.isEmpty
            ? const SizedBox.shrink()
            : HomeSavingsCard(
                goals: top,
                onOpen: () => _open(AppRoutes.savingsGoals),
              );
      },
    );

    final remittanceCard = AsyncBody(
      value: remittances,
      action: 'load remittances',
      onRetry: () => ref.invalidate(remittancesProvider),
      builder: (list) => HomeRemittanceCard(
        monthLabel: monthLabel,
        month: DashboardStats.remittanceMonth(list, monthKey, today),
        onOpen: () => _open(AppRoutes.remittances),
        onAdd: () => _open(AppRoutes.remittanceForm),
      ),
    );

    final workCard = AsyncBody(
      value: workEntries,
      action: 'load your work',
      onRetry: () => ref.invalidate(workEntriesProvider),
      builder: (list) => HomeWorkCard(
        monthLabel: monthLabel,
        summary: WorkMonthSummary.from(list, monthKey),
        totalOwedMinor: WorkMonthSummary.totalOwed(list),
        onOpen: () => _open(AppRoutes.work),
      ),
    );

    final recurringCard = AsyncBody(
      value: recurring,
      action: 'load recurring',
      onRetry: () => ref.invalidate(recurringOverviewProvider),
      builder: (overview) => HomeRecurringCard(
        overview: overview,
        foodBudget: budget.value == null
            ? null
            : RecurringMath.foodBudget(budget.value!.budgets),
        onOpen: () => _open(AppRoutes.recurring),
      ),
    );

    final recentCard = AsyncBody(
      value: transactions,
      action: 'load transactions',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) {
        final recent = FinanceInsights.recent(list, today);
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

    return Scaffold(
      appBar: AppBar(title: const Text(AppConstants.appName)),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      DashboardStats.greetingForHour(now.hour),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DashboardStats.headerDate(now),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    gap,
                    hero,
                    const SizedBox(height: 12),
                    quickActions,
                    gap,
                    const TodayTasksCard(),
                    gap,
                    recurringCard,
                    gap,
                    workCard,
                    gap,
                    monthCard,
                    gap,
                    categoryCard,
                    if (showBudget) ...[gap, budgetCard],
                    if (showSavings) ...[gap, savingsCard],
                    gap,
                    remittanceCard,
                    gap,
                    recentCard,
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
