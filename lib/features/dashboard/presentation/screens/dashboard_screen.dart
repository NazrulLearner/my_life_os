import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/domain/budget_month.dart';
import '../../../finance/domain/finance_insights.dart';
import '../../../finance/domain/finance_transaction.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../documents/presentation/providers/document_provider.dart';
import '../../../finance/domain/bill.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../../finance/presentation/providers/bill_provider.dart';
import '../../../finance/presentation/providers/remittance_provider.dart';
import '../../../finance/presentation/providers/transaction_provider.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../../planner/presentation/providers/task_provider.dart';
import '../../../recurring/presentation/providers/recurring_provider.dart';
import '../../../work/domain/work_entry.dart';
import '../../../work/presentation/providers/salary_slip_provider.dart';
import '../../../work/presentation/providers/work_provider.dart';
import '../../domain/dashboard_stats.dart';
import '../../domain/home_alerts.dart';
import '../../domain/home_summary.dart';
import '../widgets/balance_hero_card.dart';
import '../widgets/home_alerts_card.dart';
import '../widgets/home_simple_widgets.dart';
import '../widgets/month_overview_card.dart';

/// Home, simplified (2026-12-22): greeting, big balance, four quick
/// actions, one Today card, one This-month visual card, a "More"
/// tile grid and three recent rows. Every number is real data from
/// the existing providers; detail lives one tap away on the existing
/// screens (Monthly Report, Finance, Work, Recurring, ...).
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
    ref.invalidate(remittancesProvider);
    ref.invalidate(tasksProvider);
    ref.invalidate(workEntriesProvider);
    ref.invalidate(recurringOverviewProvider);
    ref.invalidate(documentsProvider);
    ref.invalidate(billsOverviewProvider);
    ref.invalidate(salarySlipsProvider);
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
    final scheme = theme.colorScheme;
    final colors = FinanceColors.of(context);
    final now = DateTime.now();
    final today = AppDates.today();
    final monthKey = today.substring(0, 7);
    final monthLabel = BudgetMonth.fromDate(now).label;

    final accounts = ref.watch(accountsProvider);
    final transactions = ref.watch(transactionsProvider);
    final remittances = ref.watch(remittancesProvider);
    final tasks = ref.watch(tasksProvider);
    final workEntries = ref.watch(workEntriesProvider);
    final recurring = ref.watch(recurringOverviewProvider);
    final documents = ref.watch(documentsProvider);
    final bills = ref.watch(billsOverviewProvider);
    final salarySlips = ref.watch(salarySlipsProvider);

    const gap = SizedBox(height: 20);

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

    final quickActions = HomeQuickActions(
      items: [
        HomeQuickAction(
          Icons.arrow_upward,
          context.tr('Expense', 'খরচ'),
          colors.expense,
          () =>
              _open(AppRoutes.transactionForm, extra: TransactionType.expense),
        ),
        HomeQuickAction(
          Icons.arrow_downward,
          context.tr('Income', 'আয়'),
          colors.income,
          () => _open(AppRoutes.transactionForm, extra: TransactionType.income),
        ),
        HomeQuickAction(
          Icons.add_task_outlined,
          context.tr('Task', 'কাজ'),
          scheme.primary,
          () => _open(AppRoutes.taskForm),
        ),
        HomeQuickAction(
          Icons.send_outlined,
          context.tr('Remittance', 'রেমিট্যান্স'),
          colors.transfer,
          () => _open(AppRoutes.remittanceForm),
        ),
      ],
    );

    final todayLines = HomeSummary.todayLines(
      tasks: tasks.value ?? const [],
      recurring: recurring.value,
      workEntries: workEntries.value ?? const [],
      today: today,
      bangla: context.isBangla,
    );
    final todayCard = HomeTodayCard(
      lines: todayLines,
      hasError: tasks.hasError || recurring.hasError || workEntries.hasError,
      onOpen: (kind) => switch (kind) {
        TodayKind.task => context.go(AppRoutes.planner),
        TodayKind.recurring => _open(AppRoutes.recurring),
        TodayKind.duty => _open(AppRoutes.work),
      },
    );

    // Alert summary: expiring documents, overdue/due-soon
    // bills, overdue salary slips. Only shown when something
    // needs attention (or a check failed).
    final alerts = HomeAlerts.from(
      documents: documents.value ?? const [],
      bills: bills.value ?? const BillOverview(bills: [], payments: []),
      salarySlips: salarySlips.value ?? const [],
      today: today,
    );
    final alertsHasError =
        documents.hasError || bills.hasError || salarySlips.hasError;
    final showAlerts = alerts.hasAny || alertsHasError;
    final alertsCard = HomeAlertsCard(
      alerts: alerts,
      hasError: alertsHasError,
      onOpen: (kind) => switch (kind) {
        HomeAlertKind.documents => _open(AppRoutes.documents),
        HomeAlertKind.bills => _open(AppRoutes.bills),
        HomeAlertKind.salarySlips => _open(AppRoutes.salarySlips),
      },
    );

    final monthTotals = transactions.value == null
        ? const MonthTotals(incomeMinor: 0, expenseMinor: 0)
        : DashboardStats.monthTotals(transactions.value!, monthKey, today);
    final monthCard = AsyncBody(
      value: transactions,
      action: 'load this month',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) => MonthOverviewCard(
        monthLabel: monthLabel,
        totals: DashboardStats.monthTotals(list, monthKey, today),
        onOpenReports: () => _open(AppRoutes.monthlyReport),
      ),
    );

    final workList = workEntries.value ?? const <WorkEntry>[];
    final tiles = HomeMoreTiles(
      tiles: [
        HomeTile(
          icon: Icons.work_outline,
          label: context.tr('Work', 'কাজ'),
          summary: HomeSummary.workTileLine(
            month: WorkMonthSummary.from(workList, monthKey),
            totalOwedMinor: WorkMonthSummary.totalOwed(workList),
            bangla: context.isBangla,
          ),
          color: scheme.primary,
          onTap: () => _open(AppRoutes.work),
        ),
        HomeTile(
          icon: Icons.send_outlined,
          label: context.tr('Remittance', 'রেমিট্যান্স'),
          summary: HomeSummary.remittanceTileLine(
            bangla: context.isBangla,
            month: DashboardStats.remittanceMonth(
              remittances.value ?? const [],
              monthKey,
              today,
            ),
          ),
          color: colors.transfer,
          onTap: () => _open(AppRoutes.remittances),
        ),
        HomeTile(
          icon: Icons.repeat_outlined,
          label: context.tr('Recurring', 'নিয়মিত'),
          summary: HomeSummary.recurringTileLine(
            recurring.value,
            bangla: context.isBangla,
          ),
          color: colors.upcoming,
          onTap: () => _open(AppRoutes.recurring),
        ),
        HomeTile(
          icon: Icons.calendar_month_outlined,
          label: context.tr('Monthly', 'মাসিক'),
          summary: HomeSummary.monthlyTileLine(
            monthTotals,
            bangla: context.isBangla,
          ),
          color: scheme.tertiary,
          onTap: () => _open(AppRoutes.monthlyReport),
        ),
        HomeTile(
          icon: Icons.checklist_outlined,
          label: context.tr('Planner', 'পরিকল্পনা'),
          summary: HomeSummary.plannerTileLine(
            tasks.value ?? const [],
            today,
            bangla: context.isBangla,
          ),
          color: scheme.primary,
          onTap: () => context.go(AppRoutes.planner),
        ),
        HomeTile(
          icon: Icons.backup_outlined,
          label: context.tr('Backup', 'ব্যাকআপ'),
          summary: context.tr('Save a copy', 'কপি রাখুন'),
          color: scheme.secondary,
          onTap: () => _open(AppRoutes.backup),
        ),
      ],
    );

    final recent = transactions.value == null
        ? const <FinanceTransaction>[]
        : FinanceInsights.recent(transactions.value!, today, limit: 3).recent;
    final recentRows = HomeRecentRows(
      recent: recent,
      onOpenAll: () => _open(AppRoutes.transactions),
      onOpenTransaction: (item) => item.loanId != null
          ? _open(AppRoutes.loanDetail, extra: item.loanId)
          : item.billId != null
          ? _open(AppRoutes.billDetail, extra: item.billId)
          : item.type.isAdjustment
          ? _open(AppRoutes.cashMilano)
          : _open(AppRoutes.transactionForm, extra: item),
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
                      DashboardStats.greetingForHour(
                        now.hour,
                        bangla: context.isBangla,
                      ),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      DashboardStats.headerDate(now, bangla: context.isBangla),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    gap,
                    hero,
                    const SizedBox(height: 8),
                    quickActions,
                    gap,
                    todayCard,
                    if (showAlerts) ...[gap, alertsCard],
                    gap,
                    monthCard,
                    gap,
                    tiles,
                    gap,
                    recentRows,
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
