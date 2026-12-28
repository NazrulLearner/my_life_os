import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/budget_month.dart';
import '../../domain/finance_insights.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/monthly_report_provider.dart';
import '../providers/transaction_provider.dart';
import '../widgets/dashboard/balance_card.dart';
import '../widgets/dashboard/dashboard_section.dart';
import '../widgets/dashboard/month_summary_card.dart';
import '../widgets/dashboard/recent_transactions_card.dart';
import '../widgets/dashboard/shortcut_row.dart';

/// The Finance tab, simplified (2026-12-22): balance, shortcuts
/// grouped as Money / Daily life / Reports, this month's summary
/// and the latest three transactions. Budgets and savings detail
/// live one tap away (their own screens and Monthly). The old
/// cross-currency Finance Reports screen was removed 2026-12-25;
/// Monthly Report is the only report. It only READS providers.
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
    ref.invalidate(monthlyReportProvider);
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
    final period = BudgetMonth.fromDate(DateTime.now());
    final accounts = ref.watch(accountsProvider);
    final report = ref.watch(monthlyReportProvider(period));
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
      title: context.tr('Money', 'টাকা'),
      items: [
        DashboardShortcut(
          Icons.account_balance_wallet_outlined,
          context.tr('Accounts', 'অ্যাকাউন্ট'),
          () => _open(AppRoutes.accounts),
          color: scheme.primary,
        ),
        DashboardShortcut(
          Icons.receipt_long_outlined,
          context.tr('Transactions', 'লেনদেন'),
          () => _open(AppRoutes.transactions),
          color: colors.transfer,
        ),
        DashboardShortcut(
          Icons.savings_outlined,
          context.tr('Budgets', 'বাজেট'),
          () => _open(AppRoutes.budgets),
          color: colors.upcoming,
        ),
        DashboardShortcut(
          Icons.flag_outlined,
          context.tr('Savings', 'সঞ্চয়'),
          () => _open(AppRoutes.savingsGoals),
          color: colors.income,
        ),
      ],
    );

    final dailyLife = ShortcutSection(
      title: context.tr('Daily life', 'দৈনন্দিন জীবন'),
      items: [
        DashboardShortcut(
          Icons.work_outline,
          context.tr('Work', 'কাজ'),
          () => _open(AppRoutes.work),
          color: scheme.primary,
        ),
        DashboardShortcut(
          Icons.send_outlined,
          context.tr('Remittance', 'রেমিট্যান্স'),
          () => _open(AppRoutes.remittances),
          color: colors.transfer,
        ),
        DashboardShortcut(
          Icons.people_alt_outlined,
          context.tr('Dena-Paona', 'দেনা-পাওনা'),
          () => _open(AppRoutes.loans),
          color: colors.income,
        ),
        DashboardShortcut(
          Icons.repeat_outlined,
          context.tr('Recurring', 'রিকারিং'),
          () => _open(AppRoutes.recurring),
          color: colors.upcoming,
        ),
        DashboardShortcut(
          Icons.balance_outlined,
          context.tr('Cash milano', 'ক্যাশ মিলানো'),
          () => _open(AppRoutes.cashMilano),
          color: scheme.primary,
        ),
        DashboardShortcut(
          Icons.payments_outlined,
          context.tr('Bill calendar', 'বিল ক্যালেন্ডার'),
          () => _open(AppRoutes.bills),
          color: colors.expense,
        ),
        DashboardShortcut(
          Icons.home_outlined,
          context.tr('Barir hishab', 'বাড়ির হিসাব'),
          () => _open(AppRoutes.barirHishab),
          color: colors.transfer,
        ),
      ],
    );

    final reports = ShortcutSection(
      title: context.tr('Reports', 'রিপোর্ট'),
      items: [
        DashboardShortcut(
          Icons.calendar_month_outlined,
          context.tr('Monthly', 'মাসিক'),
          () => _open(AppRoutes.monthlyReport),
          color: scheme.tertiary,
        ),
      ],
    );

    final monthCard = AsyncBody(
      value: report,
      action: 'load this month',
      onRetry: () => ref.invalidate(monthlyReportProvider),
      builder: (data) => MonthSummaryCard(
        monthLabel: context.tr(
          period.label,
          '${const ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'][period.month - 1]} ${period.year}',
        ),
        totals: data.totals,
        onOpenMonthly: () => _open(AppRoutes.monthlyReport),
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
          onOpenTransaction: (FinanceTransaction item) => item.loanId != null
              ? _open(AppRoutes.loanDetail, extra: item.loanId)
              : item.billId != null
              ? _open(AppRoutes.billDetail, extra: item.billId)
              : item.type.isAdjustment
              ? _open(AppRoutes.cashMilano)
              : _open(AppRoutes.transactionForm, extra: item),
          onAdd: () => _open(AppRoutes.transactionForm),
        );
      },
    );

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Finance', 'টাকা-পয়সা'))),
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
        label: Text(context.tr('Add transaction', 'লেনদেন যোগ করুন')),
      ),
    );
  }
}
