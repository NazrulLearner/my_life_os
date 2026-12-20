import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/budget_repository.dart';
import '../../domain/budget.dart';
import '../../domain/budget_month.dart';
import '../providers/budget_provider.dart';
import 'budget_form_screen.dart';

/// Monthly budgets: how much you planned for each expense category and how
/// much of it is already spent.
class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  BudgetMonth _month = BudgetMonth.fromDate(DateTime.now());
  bool _isCopying = false;

  Future<void> _copyPreviousMonth() async {
    final previous = _month.previous;
    if (previous == null || _isCopying) return;
    setState(() => _isCopying = true);
    try {
      final result = await ref
          .read(budgetRepositoryProvider)
          .copyFromPreviousMonth(_month);
      ref.invalidate(budgetSummaryProvider);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Copy finished'),
          content: Text(result.describe(previous.label)),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = error is InvalidBudgetException
          ? error.message
          : ErrorText.friendly(error, action: "copy last month's budgets");
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isCopying = false);
    }
  }

  void _openForm([Budget? budget]) {
    context.push(
      AppRoutes.budgetForm,
      extra: BudgetFormArgs(month: _month, budget: budget),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = ref.watch(budgetSummaryProvider(_month));
    final previous = _month.previous;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Budgets'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            enabled: !_isCopying,
            onSelected: (_) => _copyPreviousMonth(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'copy',
                enabled: previous != null,
                child: const Text("Copy last month's budgets"),
              ),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _MonthSwitcher(
            month: _month,
            onPrevious: _month.previous == null
                ? null
                : () => setState(() => _month = _month.previous!),
            onNext: _month.next == null
                ? null
                : () => setState(() => _month = _month.next!),
          ),
          Expanded(
            child: summary.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _ErrorState(
                message: ErrorText.friendly(error, action: 'load budgets'),
                onRetry: () => ref.invalidate(budgetSummaryProvider),
              ),
              data: (data) => data.budgets.isEmpty
                  ? _EmptyState(
                      month: _month,
                      canCopy: previous != null && !_isCopying,
                      onCopy: _copyPreviousMonth,
                      onAdd: () => _openForm(),
                      unbudgetedSpentMinor: data.unbudgetedSpentMinor,
                    )
                  : _BudgetList(data: data, onTap: _openForm),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add budget'),
      ),
    );
  }
}

class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final BudgetMonth month;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            tooltip: 'Previous month',
            onPressed: onPrevious,
          ),
          Expanded(
            child: Text(
              month.label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: 'Next month',
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// One sentence that says what "spent" means for this month.
String _phaseNote(BudgetMonthPhase phase) {
  switch (phase) {
    case BudgetMonthPhase.past:
      return "Past month: the full month's expenses are counted.";
    case BudgetMonthPhase.current:
      return 'Counting expenses up to today. Upcoming ones are not counted yet.';
    case BudgetMonthPhase.future:
      return 'Future month: nothing is counted as spent yet.';
  }
}

class _BudgetList extends StatelessWidget {
  const _BudgetList({required this.data, required this.onTap});

  final BudgetSummary data;
  final void Function(Budget budget) onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final over = data.isOver;

    return ListView(
      // Extra bottom space so the button never covers the last card.
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Total budget',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(data.totalBudgetMinor),
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                _ProgressBar(
                  progress: data.progress,
                  color: over ? colors.expense : theme.colorScheme.primary,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Spent ${Money.format(data.totalSpentMinor)}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    Text(
                      over
                          ? 'Over by ${Money.format(-data.remainingMinor)}'
                          : '${Money.format(data.remainingMinor)} left',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: over
                            ? colors.expense
                            : theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(_phaseNote(data.phase), style: theme.textTheme.bodySmall),
        ),
        for (final budget in data.budgets)
          _BudgetTile(budget: budget, onTap: () => onTap(budget)),
        if (data.unbudgetedSpentMinor > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'Spent in categories without a budget: '
              '${Money.format(data.unbudgetedSpentMinor)}',
              style: theme.textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _BudgetTile extends StatelessWidget {
  const _BudgetTile({required this.budget, required this.onTap});

  final Budget budget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final percent = budget.percentUsed;
    final barColor = budget.isOver
        ? colors.expense
        : percent >= 80
        ? colors.upcoming
        : theme.colorScheme.primary;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      budget.categoryArchived
                          ? '${budget.categoryName} (archived)'
                          : budget.categoryName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('$percent%', style: theme.textTheme.labelLarge),
                ],
              ),
              const SizedBox(height: 8),
              _ProgressBar(progress: budget.progress, color: barColor),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${Money.format(budget.spentMinor)} of '
                      '${Money.format(budget.amountMinor)}',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    budget.isOver
                        ? 'Over by ${Money.format(budget.overMinor)}'
                        : '${Money.format(budget.remainingMinor)} left',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: budget.isOver ? colors.expense : null,
                    ),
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

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(6),
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 8,
        color: color,
        backgroundColor: color.withValues(alpha: 0.18),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.month,
    required this.canCopy,
    required this.onCopy,
    required this.onAdd,
    required this.unbudgetedSpentMinor,
  });

  final BudgetMonth month;
  final bool canCopy;
  final VoidCallback onCopy;
  final VoidCallback onAdd;
  final int unbudgetedSpentMinor;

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
              Icons.savings_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'No budgets for ${month.label}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              'Set a monthly limit for a category, for example Food, '
              'and watch how much is left.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (unbudgetedSpentMinor > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Spent this month: ${Money.format(unbudgetedSpentMinor)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add budget'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: canCopy ? onCopy : null,
              child: const Text("Copy last month's budgets"),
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
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
