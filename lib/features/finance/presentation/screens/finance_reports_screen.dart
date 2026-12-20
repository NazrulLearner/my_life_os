import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../domain/account.dart';
import '../../domain/finance_report.dart';
import '../providers/account_provider.dart';
import '../providers/finance_report_provider.dart';

class FinanceReportsScreen extends ConsumerStatefulWidget {
  const FinanceReportsScreen({super.key});

  @override
  ConsumerState<FinanceReportsScreen> createState() =>
      _FinanceReportsScreenState();
}

class _FinanceReportsScreenState extends ConsumerState<FinanceReportsScreen> {
  late DateTime _month;
  DateTime? _customStart;
  DateTime? _customEnd;

  bool get _isCustom => _customStart != null && _customEnd != null;

  DateTime get _start =>
      _isCustom ? _customStart! : DateTime(_month.year, _month.month, 1);
  DateTime get _end =>
      _isCustom ? _customEnd! : DateTime(_month.year, _month.month + 1, 0);

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
  }

  void _changeMonth(int amount) {
    setState(() {
      _customStart = null;
      _customEnd = null;
      _month = DateTime(_month.year, _month.month + amount);
    });
  }

  Future<void> _chooseRange() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: today,
      initialDateRange: DateTimeRange(
        start: _start.isAfter(today)
            ? DateTime(now.year, now.month, 1)
            : _start,
        end: _end.isAfter(today) ? today : _end,
      ),
      helpText: 'Choose report date range',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _customStart = picked.start;
      _customEnd = picked.end;
    });
  }

  @override
  Widget build(BuildContext context) {
    final range = DateRange(start: _start, end: _end);
    final report = ref.watch(financeReportProvider(range));
    final accounts = ref.watch(accountsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Finance reports')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(financeReportProvider(range));
          ref.invalidate(accountsProvider);
          await Future.wait([
            ref.read(financeReportProvider(range).future),
            ref.read(accountsProvider.future),
          ]);
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _PeriodSelector(
              isCustom: _isCustom,
              month: _month,
              start: _start,
              end: _end,
              onPrevious: () => _changeMonth(-1),
              onNext: () => _changeMonth(1),
              onCustom: _chooseRange,
              onThisMonth: () => setState(() {
                final now = DateTime.now();
                _month = DateTime(now.year, now.month);
                _customStart = null;
                _customEnd = null;
              }),
            ),
            const SizedBox(height: 16),
            report.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => _ReportError(
                message: ErrorText.friendly(
                  error,
                  action: 'load the finance report',
                ),
                onRetry: () => ref.invalidate(financeReportProvider(range)),
              ),
              data: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _SummaryCards(report: data),
                  const SizedBox(height: 24),
                  _SectionTitle(
                    title: 'Monthly cash flow',
                    subtitle: 'Income vs expense · last 6 months',
                  ),
                  const SizedBox(height: 12),
                  _MonthlyCashFlowChart(months: data.monthlyCashFlow),
                  const SizedBox(height: 24),
                  _SectionTitle(
                    title: 'Income by source',
                    subtitle: 'Where your income came from in this period',
                  ),
                  const SizedBox(height: 12),
                  _CategoryBreakdown(
                    items: data.incomeByCategory,
                    total: data.incomeMinor,
                    emptyMessage: 'No income recorded in this period.',
                    barColor: FinanceColors.of(context).income,
                  ),
                  const SizedBox(height: 24),
                  _SectionTitle(
                    title: 'Expense breakdown',
                    subtitle:
                        '${data.transactionCount} income/expense transactions in this period',
                  ),
                  const SizedBox(height: 12),
                  _CategoryBreakdown(
                    items: data.expenseByCategory,
                    total: data.expenseMinor,
                    emptyMessage: 'No expenses recorded in this period.',
                    barColor: FinanceColors.of(context).expense,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const _SectionTitle(
              title: 'Account-wise balances',
              subtitle: 'Current balances · includes transactions up to today',
            ),
            const SizedBox(height: 12),
            accounts.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(20),
                  child: CircularProgressIndicator(),
                ),
              ),
              error: (error, _) => Text(
                ErrorText.friendly(error, action: 'load account balances'),
              ),
              data: (items) => _AccountBalances(accounts: items),
            ),
            const SizedBox(height: 12),
            Text(
              'Transfers are excluded from income and expense totals. Future-dated transactions are not included until their date arrives. All amounts are shown in ${AppConstants.defaultCurrency}.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector({
    required this.isCustom,
    required this.month,
    required this.start,
    required this.end,
    required this.onPrevious,
    required this.onNext,
    required this.onCustom,
    required this.onThisMonth,
  });

  final bool isCustom;
  final DateTime month;
  final DateTime start;
  final DateTime end;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onCustom;
  final VoidCallback onThisMonth;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final isCurrentMonth = month.year == now.year && month.month == now.month;
    final label = isCustom
        ? '${AppDates.display(start)} – ${AppDates.display(end)}'
        : '${_monthName(month.month)} ${month.year}';
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Column(
          children: [
            Row(
              children: [
                IconButton(
                  onPressed: isCustom ? onThisMonth : onPrevious,
                  tooltip: isCustom ? 'Back to monthly view' : 'Previous month',
                  icon: Icon(
                    isCustom
                        ? Icons.calendar_month_outlined
                        : Icons.chevron_left,
                  ),
                ),
                Expanded(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  onPressed: isCustom || isCurrentMonth ? null : onNext,
                  tooltip: 'Next month',
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onCustom,
                    icon: const Icon(Icons.date_range, size: 18),
                    label: const Text('Custom range'),
                  ),
                ),
                if (isCustom) ...[
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: onThisMonth,
                    child: const Text('This month'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCards extends StatelessWidget {
  const _SummaryCards({required this.report});
  final FinanceReport report;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _MetricCard(
                title: 'Income',
                amount: report.incomeMinor,
                icon: Icons.south_west,
                color: colors.income,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _MetricCard(
                title: 'Expense',
                amount: report.expenseMinor,
                icon: Icons.north_east,
                color: colors.expense,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_outlined,
                  color: theme.colorScheme.onPrimaryContainer,
                  size: 28,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Net cash flow',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          Money.format(report.netCashFlowMinor),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  report.netCashFlowMinor >= 0
                      ? Icons.trending_up
                      : Icons.trending_down,
                  color: theme.colorScheme.onPrimaryContainer,
                  size: 28,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.title,
    required this.amount,
    required this.icon,
    required this.color,
  });
  final String title;
  final int amount;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 19),
              const SizedBox(width: 7),
              Text(title),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(amount),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    ),
  );
}

class _MonthlyCashFlowChart extends StatelessWidget {
  const _MonthlyCashFlowChart({required this.months});
  final List<MonthlyCashFlow> months;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final maxValue = months.fold<int>(
      0,
      (max, item) => [
        max,
        item.incomeMinor,
        item.expenseMinor,
      ].reduce((a, b) => a > b ? a : b),
    );
    if (months.every(
      (item) => item.incomeMinor == 0 && item.expenseMinor == 0,
    )) {
      return const _EmptyPanel(
        message: 'No income or expense data for these months yet.',
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _LegendDot(color: colors.income, label: 'Income'),
                const SizedBox(width: 18),
                _LegendDot(color: colors.expense, label: 'Expense'),
              ],
            ),
            const SizedBox(height: 20),
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: months.map((item) {
                  final incomeHeight = maxValue == 0
                      ? 0.0
                      : 112 * item.incomeMinor / maxValue;
                  final expenseHeight = maxValue == 0
                      ? 0.0
                      : 112 * item.expenseMinor / maxValue;
                  final parts = item.monthKey.split('-');
                  final monthLabel = _monthName(int.parse(parts[1]))
                      .substring(0, 3);
                  return Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _Bar(height: incomeHeight, color: colors.income),
                              const SizedBox(width: 4),
                              _Bar(
                                height: expenseHeight,
                                color: colors.expense,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(monthLabel, style: theme.textTheme.labelSmall),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.height, required this.color});
  final double height;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    width: 13,
    height: height.clamp(2.0, 112.0).toDouble(),
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
    ),
  );
}

class _CategoryBreakdown extends StatelessWidget {
  const _CategoryBreakdown({
    required this.items,
    required this.total,
    required this.emptyMessage,
    required this.barColor,
  });
  final List<CategoryExpense> items;
  final int total;
  final String emptyMessage;
  final Color barColor;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty || total == 0) return _EmptyPanel(message: emptyMessage);
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: items.map((item) {
            final fraction = item.amountMinor / total;
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.categoryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        Money.format(item.amountMinor),
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${(fraction * 100).round()}%',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 8,
                      color: barColor,
                      backgroundColor:
                          theme.colorScheme.surfaceContainerHighest,
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

class _AccountBalances extends StatelessWidget {
  const _AccountBalances({required this.accounts});
  final List<AccountWithBalance> accounts;

  @override
  Widget build(BuildContext context) {
    if (accounts.isEmpty) {
      return const _EmptyPanel(
        message: 'Add an account to see account-wise balances.',
      );
    }
    final theme = Theme.of(context);
    final total = accounts.fold<int>(0, (sum, item) => sum + item.balanceMinor);
    return Card(
      child: Column(
        children: [
          for (var i = 0; i < accounts.length; i++) ...[
            ListTile(
              leading: CircleAvatar(child: Icon(accounts[i].account.type.icon)),
              title: Text(
                accounts[i].account.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(accounts[i].account.type.label),
              trailing: Text(
                Money.format(accounts[i].balanceMinor),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: accounts[i].balanceMinor < 0
                      ? FinanceColors.of(context).expense
                      : null,
                ),
              ),
            ),
            if (i != accounts.length - 1)
              const Divider(height: 1, indent: 16, endIndent: 16),
          ],
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Total balance',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Text(
                  Money.format(total),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, required this.subtitle});
  final String title;
  final String subtitle;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleLarge
            ?.copyWith(fontWeight: FontWeight.bold),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 9,
        height: 9,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(label, style: Theme.of(context).textTheme.labelSmall),
    ],
  );
}

class _EmptyPanel extends StatelessWidget {
  const _EmptyPanel({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Center(
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ),
  );
}

class _ReportError extends StatelessWidget {
  const _ReportError({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Icon(
            Icons.error_outline,
            size: 36,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 8),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}

String _monthName(int month) => const [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
][month - 1];
