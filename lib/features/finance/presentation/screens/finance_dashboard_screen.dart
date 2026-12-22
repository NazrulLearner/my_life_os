import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/finance_insights.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/finance_dashboard_provider.dart';
import '../providers/finance_report_provider.dart';
import '../providers/transaction_provider.dart';
import '../widgets/dashboard/balance_card.dart';
import '../widgets/dashboard/dashboard_section.dart';
import '../widgets/dashboard/month_summary_card.dart';
import '../widgets/dashboard/recent_transactions_card.dart';
import '../widgets/dashboard/shortcut_row.dart';

/// The Finance tab, simplified (2026-12-22): balance, shortcuts
/// grouped as Money / Daily life / Reports, this month's summary
/// and the latest three transactions. Budgets, savings, income
/// sources and insights detail live one tap away (their own
/// screens, Monthly and Reports). It only READS existing providers.
class FinanceDashboardScreen extends ConsumerStatefulWidget {
  const FinanceDashboardScreen({super.key});

  @override
  ConsumerState<FinanceDashboardScreen> createState() =>
      _FinanceDashboardScreenState();
}

class _FinanceDashboardScreenState extends ConsumerState<FinanceDashboardScreen>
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

  // Back from another app (maybe after midnight): recalculate the month.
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
    ref.invalidate(financeReportProvider);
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
    final scheme = Theme.of(context).colorScheme;
    final colors = FinanceColors.of(context);
    final period = DashboardPeriod.at(DateTime.now());
    final accounts = ref.watch(accountsProvider);
    final report = ref.watch(financeReportProvider(period.thisMonth));
    final transactions = ref.watch(transactionsProvider);

    const gap = SizedBox(height: 20);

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

    final money = ShortcutSection(
      title: 'Money',
      items: [
        DashboardShortcut(
          Icons.account_balance_wallet_outlined,
          'Accounts',
          () => _open(AppRoutes.accounts),
          color: scheme.primary,
        ),
        DashboardShortcut(
          Icons.receipt_long_outlined,
          'Transactions',
          () => _open(AppRoutes.transactions),
          color: colors.transfer,
        ),
        DashboardShortcut(
          Icons.savings_outlined,
          'Budgets',
          () => _open(AppRoutes.budgets),
          color: colors.upcoming,
        ),
        DashboardShortcut(
          Icons.flag_outlined,
          'Savings',
          () => _open(AppRoutes.savingsGoals),
          color: colors.income,
        ),
      ],
    );

    final dailyLife = ShortcutSection(
      title: 'Daily life',
      items: [
        DashboardShortcut(
          Icons.work_outline,
          'Work',
          () => _open(AppRoutes.work),
          color: scheme.primary,
        ),
        DashboardShortcut(
          Icons.send_outlined,
          'Remittance',
          () => _open(AppRoutes.remittances),
          color: colors.transfer,
        ),
        DashboardShortcut(
          Icons.repeat_outlined,
          'Recurring',
          () => _open(AppRoutes.recurring),
          color: colors.upcoming,
        ),
      ],
    );

    final reports = ShortcutSection(
      title: 'Reports',
      items: [
        DashboardShortcut(
          Icons.calendar_month_outlined,
          'Monthly',
          () => _open(AppRoutes.monthlyReport),
          color: scheme.tertiary,
        ),
        DashboardShortcut(
          Icons.bar_chart_outlined,
          'Reports',
          () => _open(AppRoutes.financeReports),
          color: scheme.secondary,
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
        onOpenReports: () => _open(AppRoutes.monthlyReport),
      ),
    );

    final recentCard = AsyncBody(
      value: transactions,
      action: 'load transactions',
      onRetry: () => ref.invalidate(transactionsProvider),
      builder: (list) {
        final recent = FinanceInsights.recent(list, AppDates.today(), limit: 3);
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
      appBar: AppBar(title: const Text('Finance')),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    hero,
                    gap,
                    money,
                    gap,
                    dailyLife,
                    gap,
                    reports,
                    gap,
                    monthCard,
                    gap,
                    recentCard,
                  ],
                ),
              ),
            ),
          ],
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
