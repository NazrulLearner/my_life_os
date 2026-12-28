import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/bill.dart';
import '../providers/bill_provider.dart';
import '../providers/finance_refresh.dart';
import '../widgets/bill_widgets.dart';
import '../widgets/mark_bill_paid_sheet.dart';

/// Bill calendar: this month's dues grouped by due date, with
/// overdue / due-soon summary, month totals per currency, and
/// Mark paid on every unpaid period. The All bills tab lists
/// every bill (including yearly ones due in other months and
/// inactive ones) so each stays reachable for editing.
class BillsScreen extends ConsumerStatefulWidget {
  const BillsScreen({super.key});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  late int _year;
  late int _month;
  bool _showAllBills = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _year = now.year;
    _month = now.month;
  }

  void _moveMonth(int delta) {
    final moved = DateTime(_year, _month + delta, 1);
    setState(() {
      _year = moved.year;
      _month = moved.month;
    });
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _year = now.year;
      _month = now.month;
    });
  }

  Future<void> _open(String route, {Object? extra}) async {
    await context.push(route, extra: extra);
    if (mounted) refreshBillsData(ref);
  }

  Future<void> _markPaid(BillOccurrence occurrence) async {
    final saved = await showMarkBillPaidSheet(context, occurrence);
    if (saved && mounted) {
      // The expense changed balances/reports too.
      refreshAllFinanceData(ref);
      refreshBillsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              '${occurrence.bill.name} marked paid',
              '${occurrence.bill.name} পরিশোধ হয়েছে',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(billsOverviewProvider);
    final now = DateTime.now();
    final isCurrentMonth = _year == now.year && _month == now.month;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Bill calendar', 'বিল ক্যালেন্ডার')),
        actions: [
          if (!isCurrentMonth)
            TextButton(
              onPressed: _goToday,
              child: Text(context.tr('Today', 'আজ')),
            ),
        ],
      ),
      body: overview.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load your bills'),
            'বিল লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(billsOverviewProvider),
        ),
        data: (data) {
          if (data.bills.isEmpty) {
            return _EmptyState(onAdd: () => _open(AppRoutes.billForm));
          }
          final today = AppDates.today();
          final summary = BillSummary.from(data, today);
          final occurrences = billOccurrencesInMonth(
            data,
            year: _year,
            month: _month,
          );
          final totals = BillMonthTotals.from(occurrences);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _SummaryCard(summary: summary),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(context.tr('Calendar', 'ক্যালেন্ডার')),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: const Icon(Icons.list_alt_outlined),
                    label: Text(context.tr('All bills', 'সব বিল')),
                  ),
                ],
                selected: {_showAllBills},
                onSelectionChanged: (selection) =>
                    setState(() => _showAllBills = selection.first),
              ),
              const SizedBox(height: 12),
              if (_showAllBills)
                ..._allBills(context, data, today)
              else
                ..._calendar(context, occurrences, totals, today),
              const SizedBox(height: 16),
              const BillVsRecurringHint(),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        shape: const CircleBorder(),
        tooltip: context.tr('Add bill', 'বিল যোগ করুন'),
        onPressed: () => _open(AppRoutes.billForm),
        child: const Icon(Icons.add),
      ),
    );
  }

  List<Widget> _calendar(
    BuildContext context,
    List<BillOccurrence> occurrences,
    BillMonthTotals totals,
    String today,
  ) {
    final theme = Theme.of(context);
    // Group by due date, keeping the sorted order.
    final groups = <String, List<BillOccurrence>>{};
    for (final occurrence in occurrences) {
      groups.putIfAbsent(occurrence.dueOn, () => []).add(occurrence);
    }
    return [
      Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: context.tr('Previous month', 'আগের মাস'),
            onPressed: () => _moveMonth(-1),
          ),
          Expanded(
            child: Text(
              billMonthLabel(context, _year, _month),
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: context.tr('Next month', 'পরের মাস'),
            onPressed: () => _moveMonth(1),
          ),
        ],
      ),
      const SizedBox(height: 8),
      _MonthTotalsCard(totals: totals),
      const SizedBox(height: 12),
      if (occurrences.isEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
          child: Column(
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 48,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'No bills due this month',
                  'এই মাসে কোনো বিলের শেষ তারিখ নেই',
                ),
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        )
      else
        for (final entry in groups.entries) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
            child: Text(
              billDateText(context, entry.key),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          for (final occurrence in entry.value) ...[
            _OccurrenceTile(
              occurrence: occurrence,
              today: today,
              onTap: () =>
                  _open(AppRoutes.billDetail, extra: occurrence.bill.id),
              onMarkPaid: occurrence.isPaid || !occurrence.bill.isActive
                  ? null
                  : () => _markPaid(occurrence),
            ),
            const SizedBox(height: 8),
          ],
        ],
    ];
  }

  List<Widget> _allBills(
    BuildContext context,
    BillOverview data,
    String today,
  ) {
    return [
      for (final bill in data.bills) ...[
        _BillTile(
          bill: bill,
          nextUnpaid: earliestUnpaidOccurrence(bill, data.payments, today),
          today: today,
          onTap: () => _open(AppRoutes.billDetail, extra: bill.id),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }
}

/// Overdue + due in the next 7 days, amounts per currency.
class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final BillSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final overdue = summary.overdueCount;
    final dueSoon = summary.dueSoonCount;
    final icon = overdue > 0
        ? Icons.warning_amber_outlined
        : dueSoon > 0
        ? Icons.schedule_outlined
        : Icons.check_circle_outline;
    final color = overdue > 0
        ? colors.expense
        : dueSoon > 0
        ? colors.upcoming
        : colors.income;
    String amountPart(Map<String, int> byCurrency, int unknown) {
      final parts = <String>[
        if (byCurrency.isNotEmpty) billTotalsText(byCurrency),
        if (unknown > 0)
          context.tr(
            '+ $unknown with varying amount',
            '+ $unknownটির পরিমাণ বদলায়',
          ),
      ];
      return parts.isEmpty ? '' : ' (${parts.join(' ')})';
    }

    final lines = <String>[
      if (overdue > 0)
        context.tr(
          '$overdue bill period(s) overdue'
              '${amountPart(summary.overdueByCurrency, summary.overdueUnknownCount)}',
          '$overdueটি বিলের সময় পার হয়েছে'
              '${amountPart(summary.overdueByCurrency, summary.overdueUnknownCount)}',
        ),
      if (dueSoon > 0)
        context.tr(
          '$dueSoon due in the next 7 days'
              '${amountPart(summary.dueSoonByCurrency, summary.dueSoonUnknownCount)}',
          'আগামী ৭ দিনে $dueSoonটির শেষ তারিখ'
              '${amountPart(summary.dueSoonByCurrency, summary.dueSoonUnknownCount)}',
        ),
      if (overdue == 0 && dueSoon == 0)
        context.tr(
          'Nothing overdue, and nothing due in the next 7 days.',
          'কোনো বিলের সময় পার হয়নি, আগামী ৭ দিনেও কিছু নেই।',
        ),
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in lines)
                    Text(
                      line,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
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

/// The selected month's expected and paid totals, per currency.
class _MonthTotalsCard extends StatelessWidget {
  const _MonthTotalsCard({required this.totals});

  final BillMonthTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (totals.totalCount == 0) return const SizedBox.shrink();
    final expected = totals.expectedByCurrency.isEmpty
        ? context.tr('amount varies', 'পরিমাণ বদলায়')
        : billTotalsText(totals.expectedByCurrency);
    final paid = totals.paidByCurrency.isEmpty
        ? null
        : billTotalsText(totals.paidByCurrency);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(
                'Expected this month: $expected'
                    '${totals.unknownAmountCount > 0 ? ' + ${totals.unknownAmountCount} varying' : ''}',
                'এই মাসে আনুমানিক: $expected'
                    '${totals.unknownAmountCount > 0 ? ' + ${totals.unknownAmountCount}টির পরিমাণ বদলায়' : ''}',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              context.tr(
                'Paid ${totals.paidCount} of ${totals.totalCount}'
                    '${paid == null ? '' : ' · $paid'}',
                '${totals.totalCount}টির মধ্যে ${totals.paidCount}টি পরিশোধ'
                    '${paid == null ? '' : ' · $paid'}',
              ),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _OccurrenceTile extends StatelessWidget {
  const _OccurrenceTile({
    required this.occurrence,
    required this.today,
    required this.onTap,
    required this.onMarkPaid,
  });

  final BillOccurrence occurrence;
  final String today;
  final VoidCallback onTap;
  final VoidCallback? onMarkPaid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bill = occurrence.bill;
    final payment = occurrence.payment;
    final amountText = payment != null
        ? Money.format(payment.amountMinor, currency: bill.currencyCode)
        : billAmountText(context, bill);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: const Icon(Icons.payments_outlined),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bill.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${bill.categoryName} · ${bill.accountName}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      amountText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    BillStateChip(occurrence: occurrence, today: today),
                  ],
                ),
              ),
              if (onMarkPaid != null)
                FilledButton.tonal(
                  onPressed: onMarkPaid,
                  child: Text(context.tr('Mark paid', 'পরিশোধ')),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BillTile extends StatelessWidget {
  const _BillTile({
    required this.bill,
    required this.nextUnpaid,
    required this.today,
    required this.onTap,
  });

  final Bill bill;
  final BillOccurrence? nextUnpaid;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: theme.colorScheme.primaryContainer,
                foregroundColor: theme.colorScheme.onPrimaryContainer,
                child: const Icon(Icons.payments_outlined),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      bill.name,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${billFrequencyLabel(context, bill.frequency)} · '
                      '${billAmountText(context, bill)} · '
                      '${bill.categoryName}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    if (!bill.isActive)
                      Chip(
                        label: Text(context.tr('Inactive', 'বন্ধ আছে')),
                        visualDensity: VisualDensity.compact,
                      )
                    else if (nextUnpaid != null)
                      BillStateChip(occurrence: nextUnpaid!, today: today),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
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
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.calendar_month_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No bills yet', 'এখনো কোনো বিল নেই'),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Room rent, internet, mobile, electricity — add '
                    'them with their due dates and the app will '
                    'remind you before each one is due. Marking a '
                    'bill paid records the expense; a period can '
                    'be paid only once.',
                'বাসা ভাড়া, ইন্টারনেট, মোবাইল, বিদ্যুৎ — শেষ '
                    'তারিখসহ যোগ করুন, প্রতিটির আগে অ্যাপ মনে '
                    'করিয়ে দেবে। পরিশোধ করলে খরচ লেখা হবে; '
                    'এক সময়ের বিল একবারই পরিশোধ করা যাবে।',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            const BillVsRecurringHint(),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add bill', 'বিল যোগ করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}
