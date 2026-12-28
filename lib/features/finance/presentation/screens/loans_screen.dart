import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/loan.dart';
import '../providers/finance_refresh.dart';
import '../providers/loan_provider.dart';

/// Dena-Paona: money lent to people (paona) and money borrowed
/// from people (dena), with part payments.
///
/// Loan money moves account balances but is never income or
/// expense, so it never appears in the monthly report or budgets.
class LoansScreen extends ConsumerStatefulWidget {
  const LoansScreen({super.key});

  @override
  ConsumerState<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends ConsumerState<LoansScreen> {
  LoanKind? _filter;

  Future<void> _open(String route, {Object? extra}) async {
    await context.push(route, extra: extra);
    if (mounted) refreshAllFinanceData(ref);
  }

  @override
  Widget build(BuildContext context) {
    final loans = ref.watch(loansProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Dena-Paona', 'দেনা-পাওনা'))),
      body: loans.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load Dena-Paona'),
            'দেনা-পাওনা লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(loansProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return _EmptyState(
              onAddGave: () => _open(AppRoutes.loanForm, extra: LoanKind.gave),
              onAddTook: () => _open(AppRoutes.loanForm, extra: LoanKind.took),
            );
          }
          final today = AppDates.today();
          final summary = LoanSummary.from(items, today);
          final visible = [
            for (final loan in items)
              if (_filter == null || loan.kind == _filter) loan,
          ];
          final gave = [
            for (final loan in visible)
              if (loan.kind == LoanKind.gave) loan,
          ];
          final took = [
            for (final loan in visible)
              if (loan.kind == LoanKind.took) loan,
          ];
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _SummaryCard(summary: summary),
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
                selected: {_filter},
                onSelectionChanged: (selection) =>
                    setState(() => _filter = selection.first),
              ),
              if (gave.isNotEmpty) ...[
                _SectionTitle(
                  context.tr('I gave — paona', 'আমি দিয়েছি — পাওনা'),
                ),
                for (final loan in gave) ...[
                  _LoanTile(
                    loan: loan,
                    today: today,
                    onTap: () => _open(AppRoutes.loanDetail, extra: loan.id),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
              if (took.isNotEmpty) ...[
                _SectionTitle(
                  context.tr('I took — dena', 'আমি নিয়েছি — দেনা'),
                ),
                for (final loan in took) ...[
                  _LoanTile(
                    loan: loan,
                    today: today,
                    onTap: () => _open(AppRoutes.loanDetail, extra: loan.id),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(AppRoutes.loanForm),
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add loan', 'দেনা-পাওনা যোগ করুন')),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
      child: Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final LoanSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    if (summary.byCurrency.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(Icons.check_circle_outline, color: colors.income),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  context.tr(
                    'Everything is settled. Nothing to receive or pay.',
                    'সব শোধ হয়ে গেছে। পাওনা বা দেনা কিছু বাকি নেই।',
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final totals in summary.byCurrency) ...[
              _line(
                context,
                context.tr('Paona — still to receive', 'পাওনা — এখনো পাবো'),
                Money.format(
                  totals.paonaRemainingMinor,
                  currency: totals.currencyCode,
                ),
                colors.income,
              ),
              _line(
                context,
                context.tr('Dena — still to pay', 'দেনা — এখনো দিতে হবে'),
                Money.format(
                  totals.denaRemainingMinor,
                  currency: totals.currencyCode,
                ),
                colors.expense,
              ),
              if (totals.overdueCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    context.tr(
                      '${totals.overdueCount} overdue',
                      '${totals.overdueCount}টির সময় পার হয়ে গেছে',
                    ),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
            ],
            if (summary.byPerson.isNotEmpty) ...[
              const Divider(height: 24),
              Text(
                context.tr('By person', 'মানুষ অনুযায়ী'),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              for (final person in summary.byPerson)
                _line(
                  context,
                  '${person.personName} · '
                  '${person.kind == LoanKind.gave ? context.tr('paona', 'পাওনা') : context.tr('dena', 'দেনা')}'
                  '${person.loanCount > 1 ? ' (${person.loanCount})' : ''}',
                  Money.format(
                    person.remainingMinor,
                    currency: person.currencyCode,
                  ),
                  person.kind == LoanKind.gave ? colors.income : colors.expense,
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _line(BuildContext context, String label, String value, Color color) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                value,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoanTile extends StatelessWidget {
  const _LoanTile({
    required this.loan,
    required this.today,
    required this.onTap,
  });

  final Loan loan;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final gave = loan.kind == LoanKind.gave;
    final overdue = loan.isOverdue(today);
    final color = gave ? colors.income : colors.expense;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: color.withValues(alpha: 0.14),
                foregroundColor: color,
                child: Icon(gave ? Icons.north_east : Icons.south_west),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loan.personName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      context.tr(
                        '${gave ? 'I gave' : 'I took'} '
                            '${Money.format(loan.amountMinor, currency: loan.currencyCode)}'
                            ' · ${AppDates.display(AppDates.fromDb(loan.occurredOn))}'
                            ' · ${loan.accountName}',
                        '${gave ? 'দিয়েছি' : 'নিয়েছি'} '
                            '${Money.format(loan.amountMinor, currency: loan.currencyCode)}'
                            ' · ${AppDates.display(AppDates.fromDb(loan.occurredOn))}'
                            ' · ${loan.accountName}',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (loan.paidMinor > 0 && !loan.isSettled)
                      Text(
                        context.tr(
                          'Paid back ${Money.format(loan.paidMinor, currency: loan.currencyCode)} so far',
                          'এখন পর্যন্ত ফেরত ${Money.format(loan.paidMinor, currency: loan.currencyCode)}',
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (loan.isSettled)
                          _Chip(
                            label: context.tr('Settled', 'শোধ হয়েছে'),
                            color: colors.income,
                            icon: Icons.check,
                          )
                        else if (overdue)
                          _Chip(
                            label: context.tr(
                              'Overdue by ${loan.overdueDays(today)} '
                                  '${loan.overdueDays(today) == 1 ? 'day' : 'days'}',
                              '${loan.overdueDays(today)} দিন সময় পার হয়েছে',
                            ),
                            color: theme.colorScheme.error,
                            icon: Icons.warning_amber_outlined,
                          )
                        else if (loan.dueOn != null)
                          _Chip(
                            label: context.tr(
                              'Due ${AppDates.display(AppDates.fromDb(loan.dueOn!))}',
                              'শেষ তারিখ ${AppDates.display(AppDates.fromDb(loan.dueOn!))}',
                            ),
                            color: colors.upcoming,
                            icon: Icons.schedule,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.format(
                      loan.remainingMinor,
                      currency: loan.currencyCode,
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: overdue ? theme.colorScheme.error : color,
                    ),
                  ),
                  Text(
                    context.tr('remaining', 'বাকি'),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.color, required this.icon});

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAddGave, required this.onAddTook});

  final VoidCallback onAddGave;
  final VoidCallback onAddTook;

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
              Icons.people_alt_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No Dena-Paona yet', 'এখনো দেনা-পাওনা নেই'),
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Money you lend to someone, or borrow from someone, '
                    'lives here — with part payments and due dates. It '
                    'moves your account balance but is never counted as '
                    'income or expense.',
                'কাউকে টাকা ধার দিলে বা কারো কাছ থেকে নিলে তা এখানে '
                    'থাকবে — আংশিক ফেরত আর শেষ তারিখসহ। এতে অ্যাকাউন্টের '
                    'ব্যালেন্স বদলাবে, কিন্তু আয় বা খরচ হিসেবে ধরা হবে না।',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  onPressed: onAddGave,
                  icon: const Icon(Icons.north_east),
                  label: Text(context.tr('I gave (paona)', 'আমি দিয়েছি')),
                ),
                OutlinedButton.icon(
                  onPressed: onAddTook,
                  icon: const Icon(Icons.south_west),
                  label: Text(context.tr('I took (dena)', 'আমি নিয়েছি')),
                ),
              ],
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
