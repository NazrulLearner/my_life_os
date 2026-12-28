import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/loan.dart';
import '../providers/finance_refresh.dart';
import '../providers/loan_provider.dart';
import '../widgets/loan_tile.dart';

/// Settled Dena-Paona, on its own screen (the check icon at the
/// top right of the Dena-Paona page) so the main screen only
/// shows what is still open.
///
/// Finished loans can be filtered by person name, by the date
/// they were settled, and by Paona/Dena.
class SettledLoansScreen extends ConsumerStatefulWidget {
  const SettledLoansScreen({super.key});

  @override
  ConsumerState<SettledLoansScreen> createState() => _SettledLoansScreenState();
}

class _SettledLoansScreenState extends ConsumerState<SettledLoansScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _query = '';
  LoanKind? _kind;
  SettledDateFilter _dateFilter = SettledDateFilter.allTime;
  DateTimeRange? _customRange;

  bool get _hasFilters =>
      _query.trim().isNotEmpty ||
      _kind != null ||
      _dateFilter != SettledDateFilter.allTime;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _query = '';
      _kind = null;
      _dateFilter = SettledDateFilter.allTime;
      _customRange = null;
    });
  }

  Future<void> _chooseCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange:
          _customRange ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month, now.day),
          ),
      helpText: context.tr('Settled between', 'শোধ হয়েছে এই সময়ে'),
    );
    if (picked != null && mounted) {
      setState(() {
        _customRange = picked;
        _dateFilter = SettledDateFilter.custom;
      });
    }
  }

  Future<void> _openDetail(Loan loan) async {
    await context.push(AppRoutes.loanDetail, extra: loan.id);
    if (mounted) refreshAllFinanceData(ref);
  }

  @override
  Widget build(BuildContext context) {
    final loans = ref.watch(loansProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Settled', 'শোধ হয়েছে'))),
      body: loans.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load Dena-Paona'),
                    'দেনা-পাওনা লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(loansProvider),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (items) {
          final today = AppDates.today();
          final allSettled = settledLoans(items);
          if (allSettled.isEmpty) return const _NothingSettled();
          final visible = filterSettledLoans(
            items,
            query: _query,
            kind: _kind,
            dateFilter: _dateFilter,
            today: today,
            customStart: _customRange == null
                ? null
                : AppDates.toDb(_customRange!.start),
            customEnd: _customRange == null
                ? null
                : AppDates.toDb(_customRange!.end),
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              TextField(
                controller: _searchController,
                onChanged: (value) => setState(() => _query = value),
                decoration: InputDecoration(
                  hintText: context.tr('Search by name', 'নাম দিয়ে খুঁজুন'),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          tooltip: context.tr('Clear search', 'খোঁজ মুছুন'),
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() {
                            _searchController.clear();
                            _query = '';
                          }),
                        ),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              SegmentedButton<LoanKind?>(
                segments: [
                  ButtonSegment(
                    value: null,
                    label: Text(context.tr('All', 'সব')),
                  ),
                  ButtonSegment(
                    value: LoanKind.gave,
                    label: Text(context.tr('Paona (I gave)', 'পাওনা')),
                  ),
                  ButtonSegment(
                    value: LoanKind.took,
                    label: Text(context.tr('Dena (I took)', 'দেনা')),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: (selection) =>
                    setState(() => _kind = selection.first),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _dateChip(
                    SettledDateFilter.allTime,
                    context.tr('All time', 'সব সময়'),
                  ),
                  _dateChip(
                    SettledDateFilter.thisMonth,
                    context.tr('This month', 'এই মাস'),
                  ),
                  _dateChip(
                    SettledDateFilter.lastMonth,
                    context.tr('Last month', 'গত মাস'),
                  ),
                  ChoiceChip(
                    avatar: const Icon(Icons.date_range_outlined, size: 18),
                    label: Text(
                      _dateFilter == SettledDateFilter.custom &&
                              _customRange != null
                          ? '${AppDates.display(_customRange!.start)} – '
                                '${AppDates.display(_customRange!.end)}'
                          : context.tr('Custom dates', 'তারিখ বেছে নিন'),
                    ),
                    selected: _dateFilter == SettledDateFilter.custom,
                    onSelected: (_) => _chooseCustomRange(),
                  ),
                  if (_hasFilters)
                    ActionChip(
                      avatar: const Icon(
                        Icons.filter_alt_off_outlined,
                        size: 18,
                      ),
                      label: Text(context.tr('Clear filters', 'ফিল্টার মুছুন')),
                      onPressed: _clearFilters,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (visible.isEmpty)
                _NoMatches(onClear: _clearFilters)
              else ...[
                _SummaryLine(loans: visible),
                const SizedBox(height: 8),
                for (final loan in visible) ...[
                  LoanTile(
                    loan: loan,
                    today: today,
                    onTap: () => _openDetail(loan),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          );
        },
      ),
    );
  }

  Widget _dateChip(SettledDateFilter filter, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _dateFilter == filter,
      onSelected: (_) => setState(() => _dateFilter = filter),
    );
  }
}

/// "3 settled · QAR 1,500 · BDT 20,000" — totals stay per
/// currency, QAR and BDT are never added together.
class _SummaryLine extends StatelessWidget {
  const _SummaryLine({required this.loans});

  final List<Loan> loans;

  @override
  Widget build(BuildContext context) {
    final totals = <String, int>{};
    for (final loan in loans) {
      totals[loan.currencyCode] =
          (totals[loan.currencyCode] ?? 0) + loan.amountMinor;
    }
    final currencies = totals.keys.toList()..sort();
    final parts = [
      context.tr('${loans.length} settled', '${loans.length}টি শোধ হয়েছে'),
      for (final currency in currencies)
        Money.format(totals[currency]!, currency: currency),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        parts.join(' · '),
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

/// No loan has ever been settled yet.
class _NothingSettled extends StatelessWidget {
  const _NothingSettled();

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
              Icons.check_circle_outline,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('Nothing settled yet', 'এখনো কিছু শোধ হয়নি'),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'When a Dena-Paona is fully paid back, it will '
                    'move here — with the day it was settled.',
                'কোনো দেনা-পাওনা পুরো শোধ হলে তা এখানে আসবে — '
                    'শোধের তারিখসহ।',
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Settled loans exist, but none match the current filters.
class _NoMatches extends StatelessWidget {
  const _NoMatches({required this.onClear});

  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
      child: Column(
        children: [
          Icon(
            Icons.search_off_outlined,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            context.tr('No matches', 'কিছু পাওয়া যায়নি'),
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            context.tr(
              'No settled loan matches this name, date or '
                  'Paona/Dena filter.',
              'এই নাম, তারিখ বা পাওনা/দেনা ফিল্টারে কোনো '
                  'শোধ হওয়া দেনা-পাওনা নেই।',
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: onClear,
            icon: const Icon(Icons.filter_alt_off_outlined),
            label: Text(context.tr('Clear filters', 'ফিল্টার মুছুন')),
          ),
        ],
      ),
    );
  }
}
