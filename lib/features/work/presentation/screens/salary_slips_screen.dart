import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/salary_slip.dart';
import '../providers/salary_slip_provider.dart';
import '../widgets/mark_salary_received_sheet.dart';
import '../widgets/salary_slip_widgets.dart';

/// Salary slip history: filter by year, yearly totals with a
/// month-by-month expected-vs-received comparison, and the slips
/// themselves. Expected slips whose month is over stand out as
/// not received yet.
class SalarySlipsScreen extends ConsumerStatefulWidget {
  const SalarySlipsScreen({super.key});

  @override
  ConsumerState<SalarySlipsScreen> createState() => _SalarySlipsScreenState();
}

class _SalarySlipsScreenState extends ConsumerState<SalarySlipsScreen> {
  /// Null = all years.
  int? _year;
  bool _yearInitialized = false;

  Future<void> _add() async {
    await context.push(AppRoutes.salarySlipForm);
    if (mounted) refreshSalarySlipsData(ref);
  }

  Future<void> _open(SalarySlip slip) async {
    await context.push(AppRoutes.salarySlipDetail, extra: slip.id);
    if (mounted) refreshSalarySlipsData(ref);
  }

  Future<void> _markReceived(SalarySlip slip) async {
    final saved = await showMarkSalaryReceivedSheet(context, slip);
    if (saved && mounted) {
      refreshSalarySlipsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Salary marked received.',
              'বেতন পাওয়া গেছে হিসেবে সেভ হয়েছে।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final slips = ref.watch(salarySlipsProvider);
    final today = AppDates.today();
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Salary slips', 'বেতনের স্লিপ'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _add,
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add slip', 'স্লিপ যোগ করুন')),
      ),
      body: slips.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load salary slips'),
                    'বেতনের স্লিপ লোড করা যায়নি।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref.invalidate(salarySlipsProvider),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (list) {
          if (list.isEmpty) return _EmptyState(onAdd: _add);
          final years = {for (final slip in list) slip.year}.toList()
            ..sort((a, b) => b - a);
          if (!_yearInitialized) {
            _yearInitialized = true;
            final thisYear = DateTime.now().year;
            _year = years.contains(thisYear) ? thisYear : years.first;
          }
          final visible = _year == null
              ? list
              : list.where((s) => s.year == _year).toList();
          final totalsYear = _year ?? years.first;
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(salarySlipsProvider);
              try {
                await ref.read(salarySlipsProvider.future);
              } catch (_) {
                // The list below shows its own error.
              }
            },
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          context.tr(
                            'Salary history: expected vs actually received, '
                                'with deductions. (Duty calculation export '
                                'is the share icon on the Work screen.)',
                            'বেতনের ইতিহাস: প্রত্যাশিত বনাম আসলে পাওয়া, '
                                'কাটাসহ। (ডিউটি হিসাব এক্সপোর্ট Work '
                                'স্ক্রিনের শেয়ার আইকনে।)',
                          ),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              ChoiceChip(
                                label: Text(context.tr('All years', 'সব বছর')),
                                selected: _year == null,
                                onSelected: (_) => setState(() => _year = null),
                              ),
                              for (final year in years) ...[
                                const SizedBox(width: 8),
                                ChoiceChip(
                                  label: Text('$year'),
                                  selected: _year == year,
                                  onSelected: (_) =>
                                      setState(() => _year = year),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _YearTotalsCard(
                          totals: SalaryYearTotals.from(list, totalsYear),
                        ),
                        const SizedBox(height: 16),
                        if (visible.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 32),
                            child: Text(
                              context.tr(
                                'No salary slips in $_year yet.',
                                '$_year সালে এখনো কোনো বেতনের স্লিপ নেই।',
                              ),
                              textAlign: TextAlign.center,
                            ),
                          )
                        else if (_year != null)
                          for (final slip in visible)
                            _SlipTile(
                              slip: slip,
                              today: today,
                              onTap: () => _open(slip),
                              onMarkReceived: slip.isReceived
                                  ? null
                                  : () => _markReceived(slip),
                            )
                        else
                          for (final year in years) ...[
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                              child: Text(
                                '$year',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                            for (final slip in visible.where(
                              (s) => s.year == year,
                            ))
                              _SlipTile(
                                slip: slip,
                                today: today,
                                onTap: () => _open(slip),
                                onMarkReceived: slip.isReceived
                                    ? null
                                    : () => _markReceived(slip),
                              ),
                          ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _YearTotalsCard extends StatelessWidget {
  const _YearTotalsCard({required this.totals});

  final SalaryYearTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxMinor = totals.months.fold(
      0,
      (max, m) => m.expectedMinor > max
          ? m.expectedMinor
          : (m.receivedMinor > max ? m.receivedMinor : max),
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr(
                '${totals.year} totals · ${totals.receivedCount} of '
                    '${totals.slipCount} slips received',
                '${totals.year} সালের মোট · ${totals.slipCount}টি '
                    'স্লিপের ${totals.receivedCount}টি পাওয়া গেছে',
              ),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            SalarySummaryRow(
              label: context.tr(
                'Expected (gross, all slips)',
                'প্রত্যাশিত (মোট, সব স্লিপ)',
              ),
              value: Money.format(totals.expectedMinor),
            ),
            SalarySummaryRow(
              label: context.tr(
                'Deductions (received slips)',
                'কাটা (পাওয়া স্লিপে)',
              ),
              value: '−${Money.format(totals.deductionsMinor)}',
            ),
            SalarySummaryRow(
              label: context.tr('Received', 'পাওয়া গেছে'),
              value: Money.format(totals.receivedMinor),
              bold: true,
            ),
            SalarySummaryRow(
              label: context.tr(
                'Difference vs net expected (received slips)',
                'নেট প্রত্যাশিতের সঙ্গে পার্থক্য (পাওয়া স্লিপে)',
              ),
              value: salarySignedMoney(totals.differenceMinor),
              valueColor: salaryDifferenceColor(
                context,
                totals.differenceMinor,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                _LegendDot(color: theme.colorScheme.surfaceContainerHighest),
                const SizedBox(width: 6),
                Text(
                  context.tr('Expected', 'প্রত্যাশিত'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(width: 16),
                _LegendDot(color: theme.colorScheme.primary),
                const SizedBox(width: 6),
                Text(
                  context.tr('Received', 'পাওয়া গেছে'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final month in totals.months)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    SizedBox(
                      width: 44,
                      child: Text(
                        SalaryPeriod.monthName(
                          month.month,
                          bangla: context.isBangla,
                        ).substring(0, context.isBangla ? 4 : 3),
                        style: theme.textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Expanded(
                      child: Column(
                        children: [
                          _Bar(
                            fraction: maxMinor == 0
                                ? 0
                                : month.expectedMinor / maxMinor,
                            color: theme.colorScheme.surfaceContainerHighest,
                          ),
                          const SizedBox(height: 2),
                          _Bar(
                            fraction: maxMinor == 0
                                ? 0
                                : month.receivedMinor / maxMinor,
                            color: theme.colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 104,
                      child: Text(
                        month.hasSlip ? Money.format(month.receivedMinor) : '—',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 7,
        child: Stack(
          children: [
            Positioned.fill(
              child: ColoredBox(
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
              ),
            ),
            FractionallySizedBox(
              widthFactor: fraction.clamp(0, 1).toDouble(),
              child: ColoredBox(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlipTile extends StatelessWidget {
  const _SlipTile({
    required this.slip,
    required this.today,
    required this.onTap,
    required this.onMarkReceived,
  });

  final SalarySlip slip;
  final String today;
  final VoidCallback onTap;
  final VoidCallback? onMarkReceived;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = slip.stateOn(today);
    final subtitle = slip.isReceived
        ? context.tr(
            'Received ${Money.format(slip.actualReceivedMinor ?? 0)}'
                '${slip.receivedOn == null ? '' : ' · ${salaryDateText(context, slip.receivedOn!)}'}'
                ' · ${salarySignedMoney(slip.differenceVsNetMinor ?? 0)} vs net',
            'পাওয়া ${Money.format(slip.actualReceivedMinor ?? 0)}'
                '${slip.receivedOn == null ? '' : ' · ${salaryDateText(context, slip.receivedOn!)}'}'
                ' · নেটের সঙ্গে ${salarySignedMoney(slip.differenceVsNetMinor ?? 0)}',
          )
        : context.tr(
            'Expected ${Money.format(slip.expectedMinor)}'
                '${slip.deductionsTotalMinor > 0 ? ' · net ${Money.format(slip.netExpectedMinor)}' : ''}',
            'প্রত্যাশিত ${Money.format(slip.expectedMinor)}'
                '${slip.deductionsTotalMinor > 0 ? ' · নেট ${Money.format(slip.netExpectedMinor)}' : ''}',
          );
    return Card(
      color: state == SalarySlipState.overdue
          ? theme.colorScheme.errorContainer.withValues(alpha: 0.45)
          : null,
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(
            slip.isReceived ? Icons.payments_outlined : Icons.schedule_outlined,
          ),
        ),
        title: Text(
          '${salaryPeriodText(context, slip.period)} · ${slip.employerName}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(subtitle),
        trailing: onMarkReceived == null
            ? SalaryStateChip(slip: slip, today: today)
            : FilledButton.tonal(
                onPressed: onMarkReceived,
                child: Text(context.tr('Received', 'পাওয়া গেছে')),
              ),
        onTap: onTap,
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No salary slips yet', 'এখনো বেতনের স্লিপ নেই'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Record each month\'s salary: what was expected, '
                    'what was deducted, and what actually arrived. '
                    'Marking a slip received never counts the same '
                    'salary twice.',
                'প্রতি মাসের বেতন লিখুন: কত আসার কথা ছিল, কত '
                    'কাটা হয়েছে, আর আসলে কত এসেছে। পাওয়া গেছে '
                    'চিহ্নিত করলে একই বেতন দুইবার গোনা হবে না।',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(
                context.tr('Add salary slip', 'বেতনের স্লিপ যোগ করুন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
