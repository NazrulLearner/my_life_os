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
import '../widgets/add_loan_payment_sheet.dart';
import '../widgets/loan_tile.dart';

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

  /// The round + button: choose Add loan or Add payment.
  Future<void> _showAddMenu(List<Loan> items) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => const _AddMenuSheet(),
    );
    if (!mounted) return;
    if (action == 'loan') {
      await _open(AppRoutes.loanForm);
    } else if (action == 'payment') {
      await _addPayment(items);
    }
  }

  /// Add payment from the list: ONE form opens straight away,
  /// with the person chosen from a dropdown inside it.
  Future<void> _addPayment(List<Loan> items) async {
    final result = await showAddPaymentFormSheet(context, openLoans(items));
    if (!mounted) return;
    if (result == AddPaymentResult.addLoan) {
      await _open(AppRoutes.loanForm);
    } else if (result == AddPaymentResult.saved) {
      refreshAllFinanceData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Payment saved', 'ফেরত সেভ হয়েছে'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loans = ref.watch(loansProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Dena-Paona', 'দেনা-পাওনা')),
        actions: [
          // Settled loans live on their own screen, so this page
          // only shows what is still open.
          IconButton(
            icon: const Icon(Icons.check_circle_outline),
            tooltip: context.tr('Settled', 'শোধ হয়েছে'),
            onPressed: () => _open(AppRoutes.settledLoans),
          ),
        ],
      ),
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
          final open = openLoans(items);
          final visible = [
            for (final loan in open)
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
                  LoanTile(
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
                  LoanTile(
                    loan: loan,
                    today: today,
                    onTap: () => _open(AppRoutes.loanDetail, extra: loan.id),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
              if (visible.isEmpty)
                _ActiveEmpty(filtered: _filter != null && open.isNotEmpty),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton(
        // Just a round +, as Mohammed asked: tapping it offers
        // Add loan and Add payment.
        shape: const CircleBorder(),
        tooltip: context.tr('Add', 'যোগ করুন'),
        onPressed: () =>
            _showAddMenu(ref.read(loansProvider).value ?? const []),
        child: const Icon(Icons.add),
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

/// What the round + button opens: Add loan or Add payment.
class _AddMenuSheet extends StatelessWidget {
  const _AddMenuSheet();

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: colors.income.withValues(alpha: 0.14),
                foregroundColor: colors.income,
                child: const Icon(Icons.people_alt_outlined),
              ),
              title: Text(context.tr('Add loan', 'দেনা-পাওনা যোগ করুন')),
              subtitle: Text(
                context.tr('Money you gave or took', 'আমি দিয়েছি বা নিয়েছি'),
              ),
              onTap: () => Navigator.pop(context, 'loan'),
            ),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: colors.transfer.withValues(alpha: 0.14),
                foregroundColor: colors.transfer,
                child: const Icon(Icons.payments_outlined),
              ),
              title: Text(context.tr('Add payment', 'ফেরত যোগ করুন')),
              subtitle: Text(
                context.tr(
                  'Part or full repayment for a person',
                  'কারো ফেরত — আংশিক বা পুরো',
                ),
              ),
              onTap: () => Navigator.pop(context, 'payment'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Friendly message when no open loan matches the filter, or
/// everything is settled (finished loans are behind the check
/// icon at the top right).
class _ActiveEmpty extends StatelessWidget {
  const _ActiveEmpty({required this.filtered});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
      child: Column(
        children: [
          Icon(
            Icons.check_circle_outline,
            size: 48,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 12),
          Text(
            filtered
                ? context.tr('Nothing here', 'এখানে কিছু নেই')
                : context.tr('Nothing active', 'চলমান কিছু নেই'),
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            filtered
                ? context.tr(
                    'No open loan matches this Paona/Dena filter. '
                        'Tap All to see everything still open.',
                    'এই পাওনা/দেনা ফিল্টারে খোলা কিছু নেই। '
                        'সব দেখতে “সব” চাপুন।',
                  )
                : context.tr(
                    'Every loan is settled. Finished loans are '
                        'behind the check icon at the top right.',
                    'সব দেনা-পাওনা শোধ হয়ে গেছে। শেষ হওয়াগুলো '
                        'উপরে ডানদিকের টিক চিহ্নে আছে।',
                  ),
            textAlign: TextAlign.center,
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
