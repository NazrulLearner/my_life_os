import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../work/domain/work_entry.dart';
import '../../domain/budget_month.dart';
import '../../domain/monthly_report.dart';
import '../providers/monthly_report_provider.dart';
import '../widgets/dashboard/dashboard_section.dart';

/// The month-end screen: the whole month in one place — money in/out
/// per currency, categories, work, remittance, food, recurring,
/// savings, and the change vs last month. Read-only; share as text
/// or export the month's transactions as CSV for Excel.
class MonthlyReportScreen extends ConsumerStatefulWidget {
  const MonthlyReportScreen({super.key});

  @override
  ConsumerState<MonthlyReportScreen> createState() =>
      _MonthlyReportScreenState();
}

class _MonthlyReportScreenState extends ConsumerState<MonthlyReportScreen> {
  late BudgetMonth _month;
  bool _sharing = false;

  @override
  void initState() {
    super.initState();
    _month = BudgetMonth.fromDate(DateTime.now());
  }

  bool get _isCurrentMonth =>
      _month.key == BudgetMonth.fromDate(DateTime.now()).key;

  Future<void> _shareText(MonthlyReport report) async {
    setState(() => _sharing = true);
    try {
      await SharePlus.instance.share(
        ShareParams(
          title: 'Monthly report ${report.month.label}',
          subject: 'My Life OS monthly report — ${report.month.label}',
          text: monthlyReportText(report),
        ),
      );
    } catch (error) {
      _showError(
        error,
        'share the report',
        'রিপোর্টটি শেয়ার করা যায়নি। আবার চেষ্টা করুন।',
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _shareCsv(MonthlyReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.tr('Export CSV for Excel?', 'Excel-এর জন্য CSV পাঠাবেন?'),
        ),
        content: Text(
          context.tr(
            'This file contains all your transactions for the month — '
                'your money data. Share it only to your own Drive, email '
                'or computer, like a backup.',
            'এই ফাইলে মাসের সব লেনদেন আছে — আপনার টাকার তথ্য। ব্যাকআপের '
                'মতো শুধু নিজের Drive, ইমেইল বা কম্পিউটারে শেয়ার করুন।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Share CSV', 'CSV শেয়ার করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _sharing = true);
    try {
      final cache = await getTemporaryDirectory();
      final file = File(p.join(cache.path, monthlyCsvFileName(report.month)));
      await file.writeAsBytes(monthlyTransactionsCsv(report), flush: true);
      await SharePlus.instance.share(
        ShareParams(
          title: 'Transactions ${report.month.label}',
          subject: 'My Life OS transactions — ${report.month.label}',
          files: [
            XFile(
              file.path,
              name: monthlyCsvFileName(report.month),
              mimeType: 'text/csv',
            ),
          ],
          fileNameOverrides: [monthlyCsvFileName(report.month)],
        ),
      );
    } catch (error) {
      _showError(
        error,
        'export the CSV',
        'CSV পাঠানো যায়নি। আবার চেষ্টা করুন।',
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  void _showError(Object error, String action, String bangla) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(ErrorText.friendly(error, action: action), bangla),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(monthlyReportProvider(_month));
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Monthly report', 'মাসিক রিপোর্ট')),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(monthlyReportProvider(_month));
          try {
            await ref.read(monthlyReportProvider(_month).future);
          } catch (_) {
            // The error card below says what happened.
          }
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            _MonthPicker(
              month: _month,
              canGoNext: !_isCurrentMonth,
              onPrevious: () =>
                  setState(() => _month = _month.previous ?? _month),
              onNext: () => setState(() => _month = _month.next ?? _month),
            ),
            const SizedBox(height: 16),
            report.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (error, _) => DashboardCard(
                title: context.tr(
                  'Could not load the report',
                  'রিপোর্ট লোড করা যায়নি',
                ),
                icon: Icons.error_outline,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.tr(
                        ErrorText.friendly(error, action: 'load the report'),
                        'রিপোর্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      onPressed: () =>
                          ref.invalidate(monthlyReportProvider(_month)),
                      child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                    ),
                  ],
                ),
              ),
              data: (data) => _ReportBody(
                report: data,
                sharing: _sharing,
                onShareText: () => _shareText(data),
                onShareCsv: () => _shareCsv(data),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthPicker extends StatelessWidget {
  const _MonthPicker({
    required this.month,
    required this.canGoNext,
    required this.onPrevious,
    required this.onNext,
  });

  final BudgetMonth month;
  final bool canGoNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          children: [
            IconButton(
              onPressed: month.hasPrevious ? onPrevious : null,
              tooltip: context.tr('Previous month', 'আগের মাস'),
              icon: const Icon(Icons.chevron_left),
            ),
            Expanded(
              child: Text(
                _monthLabel(context, month),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              onPressed: canGoNext && month.hasNext ? onNext : null,
              tooltip: context.tr('Next month', 'পরের মাস'),
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReportBody extends StatelessWidget {
  const _ReportBody({
    required this.report,
    required this.sharing,
    required this.onShareText,
    required this.onShareCsv,
  });

  final MonthlyReport report;
  final bool sharing;
  final VoidCallback onShareText;
  final VoidCallback onShareCsv;

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 16);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: sharing ? null : onShareText,
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(context.tr('Share report', 'রিপোর্ট শেয়ার করুন')),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: sharing ? null : onShareCsv,
                icon: const Icon(Icons.table_view_outlined, size: 18),
                label: Text(context.tr('CSV for Excel', 'Excel-এর জন্য CSV')),
              ),
            ),
          ],
        ),
        gap,
        _MoneyCard(report: report),
        gap,
        _CategoryCard(
          title: context.tr('Expense by category', 'ক্যাটাগরি অনুযায়ী খরচ'),
          icon: Icons.arrow_upward,
          rows: report.expenseByCategory,
          color: FinanceColors.of(context).expense,
        ),
        gap,
        _CategoryCard(
          title: context.tr('Income by category', 'ক্যাটাগরি অনুযায়ী আয়'),
          icon: Icons.arrow_downward,
          rows: report.incomeByCategory,
          color: FinanceColors.of(context).income,
        ),
        gap,
        _WorkCard(report: report),
        gap,
        _RemittanceCard(report: report),
        gap,
        _FoodCard(report: report),
        gap,
        _RecurringCard(report: report),
        gap,
        _SavingsCard(report: report),
        if (report.changes.isNotEmpty) ...[gap, _ChangeCard(report: report)],
        const SizedBox(height: 12),
        Text(
          context.tr(
            'Transfers are not counted as income or expense. '
                'Future-dated entries count when their date arrives. '
                'Money sent home counts once, as its expense. '
                'Different currencies are never added together.',
            'ট্রান্সফার আয় বা খরচ হিসেবে ধরা হয় না। '
                'ভবিষ্যৎ তারিখের লেখা তারিখ এলে ধরা হয়। '
                'বাড়িতে পাঠানো টাকা একবারই, তার খরচ হিসেবে ধরা হয়। '
                'ভিন্ন মুদ্রা কখনো একসঙ্গে যোগ করা হয় না।',
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing();

  @override
  Widget build(BuildContext context) => Text(
    context.tr('Nothing recorded this month.', 'এই মাসে কিছু লেখা হয়নি।'),
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.bold = false, this.color});

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: bold ? FontWeight.w700 : null, color: color);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 8),
          Text(value, style: style),
        ],
      ),
    );
  }
}

class _MoneyCard extends StatelessWidget {
  const _MoneyCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    return DashboardCard(
      title: context.tr('Money in and out', 'টাকা আসা-যাওয়া'),
      icon: Icons.account_balance_wallet_outlined,
      child: !report.hasMoneyData
          ? const _Nothing()
          : Column(
              children: [
                for (final t in report.totals) ...[
                  _Line(
                    context.tr('Income (${t.currency})', 'আয় (${t.currency})'),
                    Money.format(t.incomeMinor, currency: t.currency),
                    color: colors.income,
                  ),
                  _Line(
                    context.tr(
                      'Expense (${t.currency})',
                      'খরচ (${t.currency})',
                    ),
                    Money.format(t.expenseMinor, currency: t.currency),
                    color: colors.expense,
                  ),
                  _Line(
                    context.tr('Net (${t.currency})', 'নেট (${t.currency})'),
                    Money.format(t.netMinor, currency: t.currency),
                    bold: true,
                  ),
                ],
              ],
            ),
    );
  }
}

class _CategoryCard extends StatelessWidget {
  const _CategoryCard({
    required this.title,
    required this.icon,
    required this.rows,
    required this.color,
  });

  final String title;
  final IconData icon;
  final List<ReportCategoryTotal> rows;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DashboardCard(
      title: title,
      icon: icon,
      child: rows.isEmpty
          ? const _Nothing()
          : Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                row.categoryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              Money.format(
                                row.amountMinor,
                                currency: row.currency,
                              ),
                              style: theme.textTheme.labelLarge?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '${row.percent.toStringAsFixed(1)}%',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: (row.percent / 100).clamp(0.0, 1.0),
                            minHeight: 8,
                            color: color,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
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

class _WorkCard extends StatelessWidget {
  const _WorkCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final w = report.work;
    return DashboardCard(
      title: context.tr('Work', 'কাজ'),
      icon: Icons.work_outline,
      child: !report.hasWork
          ? const _Nothing()
          : Column(
              children: [
                _Line(context.tr('Duty days', 'ডিউটির দিন'), '${w.dutyDays}'),
                _Line(
                  context.tr('Basic hours', 'মূল ঘণ্টা'),
                  WorkMath.formatMinutes(w.basicMinutes),
                ),
                _Line(
                  context.tr('Overtime', 'ওভারটাইম'),
                  WorkMath.formatMinutes(w.overtimeMinutes),
                ),
                _Line(context.tr('Extra jobs', 'বাড়তি কাজ'), '${w.extraJobs}'),
                _Line(
                  context.tr('Promised', 'কথা ছিল'),
                  Money.format(w.promisedMinor),
                ),
                _Line(
                  context.tr('Received', 'পেয়েছেন'),
                  Money.format(w.receivedMinor),
                ),
                _Line(
                  context.tr('Still owed', 'এখনো বাকি'),
                  Money.format(w.owedMinor),
                  bold: true,
                ),
              ],
            ),
    );
  }
}

class _RemittanceCard extends StatelessWidget {
  const _RemittanceCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      title: context.tr('Remittance sent home', 'বাড়িতে পাঠানো রেমিট্যান্স'),
      icon: Icons.send_outlined,
      child: !report.hasRemittance
          ? const _Nothing()
          : Column(
              children: [
                _Line(
                  context.tr('Times sent', 'কতবার পাঠানো'),
                  '${report.remittanceCount}',
                ),
                _Line(
                  context.tr('Sent', 'পাঠানো'),
                  Money.format(report.remittanceSentMinor),
                ),
                _Line(
                  context.tr('Fee', 'ফি'),
                  Money.format(report.remittanceFeeMinor),
                ),
                _Line(
                  context.tr('Received at home', 'বাড়িতে পেয়েছে'),
                  Money.format(report.remittanceReceivedMinor, currency: 'BDT'),
                  bold: true,
                ),
                if (report.remittancePendingCount > 0)
                  _Line(
                    context.tr(
                      'Still marked sent (not received yet)',
                      'এখনো পাঠানো চিহ্ন দেওয়া (পায়নি)',
                    ),
                    '${report.remittancePendingCount}',
                  ),
              ],
            ),
    );
  }
}

class _FoodCard extends StatelessWidget {
  const _FoodCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    final budget = report.foodBudgetMinor;
    final spentQar = report.foodSpentByCurrency
        .where((row) => row.currency == 'QAR')
        .fold<int>(0, (sum, row) => sum + row.spentMinor);
    return DashboardCard(
      title: context.tr('Food', 'খাবার'),
      icon: Icons.restaurant_outlined,
      child: !report.hasFood
          ? const _Nothing()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final row in report.foodSpentByCurrency)
                  _Line(
                    context.tr(
                      'Spent (${row.currency})',
                      'খরচ (${row.currency})',
                    ),
                    Money.format(row.spentMinor, currency: row.currency),
                  ),
                if (budget == null)
                  _Line(
                    context.tr('Budget', 'বাজেট'),
                    context.tr(
                      'No Food budget set',
                      'খাবারের বাজেট ঠিক করা নেই',
                    ),
                  )
                else ...[
                  _Line(context.tr('Budget', 'বাজেট'), Money.format(budget)),
                  _Line(
                    spentQar > budget
                        ? context.tr('Over budget', 'বাজেটের বেশি')
                        : context.tr('Left', 'বাকি'),
                    Money.format((budget - spentQar).abs()),
                    bold: true,
                    color: spentQar > budget
                        ? FinanceColors.of(context).expense
                        : null,
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: budget <= 0
                          ? 0
                          : (spentQar / budget).clamp(0.0, 1.0),
                      minHeight: 8,
                      color: spentQar > budget
                          ? FinanceColors.of(context).expense
                          : null,
                      backgroundColor: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest,
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}

class _RecurringCard extends StatelessWidget {
  const _RecurringCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      title: context.tr('Recurring', 'রিকারিং'),
      icon: Icons.repeat_outlined,
      child: report.recurring.isEmpty
          ? const _Nothing()
          : Column(
              children: [
                for (final line in report.recurring)
                  _Line(
                    line.title,
                    line.confirmedAmountMinor == null
                        ? _statusLabel(context, line.status)
                        : '${_statusLabel(context, line.status)} · '
                              '${Money.format(line.confirmedAmountMinor!, currency: line.currency ?? 'QAR')}',
                  ),
              ],
            ),
    );
  }
}

class _SavingsCard extends StatelessWidget {
  const _SavingsCard({required this.report});
  final MonthlyReport report;

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      title: context.tr('Savings set aside', 'আলাদা রাখা সঞ্চয়'),
      icon: Icons.flag_outlined,
      child: !report.hasSavings
          ? const _Nothing()
          : Column(
              children: [
                for (final row in report.savingsByCurrency)
                  _Line(
                    context.tr(
                      'Net (${row.currency}) · '
                          '${row.count} ${row.count == 1 ? 'entry' : 'entries'}',
                      'নেট (${row.currency}) · ${row.count}টি লেখা',
                    ),
                    Money.format(row.netMinor, currency: row.currency),
                  ),
              ],
            ),
    );
  }
}

class _ChangeCard extends StatelessWidget {
  const _ChangeCard({required this.report});
  final MonthlyReport report;

  String _delta(int delta, String currency, int? percentTenths) {
    final sign = delta > 0 ? '+' : '';
    final amount = '$sign${Money.format(delta, currency: currency)}';
    if (percentTenths == null) return amount;
    final percentSign = percentTenths > 0 ? '+' : '';
    return '$amount ($percentSign${(percentTenths / 10).toStringAsFixed(1)}%)';
  }

  @override
  Widget build(BuildContext context) {
    return DashboardCard(
      title: context.tr(
        'Compared with ${report.previousMonthLabel}',
        '${report.month.previous == null ? report.previousMonthLabel : _monthLabel(context, report.month.previous!)}-এর সঙ্গে তুলনা',
      ),
      icon: Icons.compare_arrows_outlined,
      child: Column(
        children: [
          for (final change in report.changes) ...[
            _Line(
              context.tr(
                'Income (${change.currency})',
                'আয় (${change.currency})',
              ),
              _delta(
                change.incomeDeltaMinor,
                change.currency,
                change.incomePercentTenths,
              ),
            ),
            _Line(
              context.tr(
                'Expense (${change.currency})',
                'খরচ (${change.currency})',
              ),
              _delta(
                change.expenseDeltaMinor,
                change.currency,
                change.expensePercentTenths,
              ),
            ),
            _Line(
              context.tr(
                'Net (${change.currency})',
                'নেট (${change.currency})',
              ),
              _delta(
                change.netDeltaMinor,
                change.currency,
                change.netPercentTenths,
              ),
              bold: true,
            ),
          ],
        ],
      ),
    );
  }
}

/// Month name in Bangla in Bangla mode (Western digits stay).
String _monthLabel(BuildContext context, BudgetMonth month) => context.tr(
  month.label,
  '${const ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'][month.month - 1]} ${month.year}',
);

/// Recurring status code shown on screen (English keeps the raw code).
String _statusLabel(BuildContext context, String status) =>
    context.tr(status, switch (status) {
      'pending' => 'বাকি আছে',
      'confirmed' => 'নিশ্চিত করা',
      'skipped' => 'বাদ দেওয়া',
      _ => status,
    });
