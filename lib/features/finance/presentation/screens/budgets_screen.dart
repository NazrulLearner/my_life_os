import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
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
          title: Text(dialogContext.tr('Copy finished', 'কপি শেষ হয়েছে')),
          content: Text(
            dialogContext.tr(
              result.describe(previous.label),
              _describeCopyBn(result, _monthLabel(dialogContext, previous)),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(dialogContext.tr('OK', 'ঠিক আছে')),
            ),
          ],
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = context.tr(
        error is InvalidBudgetException
            ? error.message
            : ErrorText.friendly(error, action: "copy last month's budgets"),
        'গত মাসের বাজেট কপি করা যায়নি। আবার চেষ্টা করুন।',
      );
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
        title: Text(context.tr('Budgets', 'বাজেট')),
        actions: [
          PopupMenuButton<String>(
            tooltip: context.tr('More', 'আরও'),
            enabled: !_isCopying,
            onSelected: (_) => _copyPreviousMonth(),
            itemBuilder: (menuContext) => [
              PopupMenuItem(
                value: 'copy',
                enabled: previous != null,
                child: Text(
                  menuContext.tr(
                    "Copy last month's budgets",
                    'গত মাসের বাজেট কপি করুন',
                  ),
                ),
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
                message: context.tr(
                  ErrorText.friendly(error, action: 'load budgets'),
                  'বাজেট লোড করা যায়নি। আবার চেষ্টা করুন।',
                ),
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
        label: Text(context.tr('Add budget', 'বাজেট যোগ করুন')),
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
            tooltip: context.tr('Previous month', 'আগের মাস'),
            onPressed: onPrevious,
          ),
          Expanded(
            child: Text(
              _monthLabel(context, month),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            tooltip: context.tr('Next month', 'পরের মাস'),
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// One sentence that says what "spent" means for this month.
String _phaseNote(BuildContext context, BudgetMonthPhase phase) {
  switch (phase) {
    case BudgetMonthPhase.past:
      return context.tr(
        "Past month: the full month's expenses are counted.",
        'গত মাস: পুরো মাসের খরচ ধরা হয়েছে।',
      );
    case BudgetMonthPhase.current:
      return context.tr(
        'Counting expenses up to today. Upcoming ones are not counted yet.',
        'আজ পর্যন্ত খরচ ধরা হয়েছে। আসন্ন খরচ এখনো ধরা হয়নি।',
      );
    case BudgetMonthPhase.future:
      return context.tr(
        'Future month: nothing is counted as spent yet.',
        'ভবিষ্যতের মাস: এখনো কিছু খরচ হিসেবে ধরা হয়নি।',
      );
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
                  context.tr('Total budget', 'মোট বাজেট'),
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
                        context.tr(
                          'Spent ${Money.format(data.totalSpentMinor)}',
                          'খরচ হয়েছে ${Money.format(data.totalSpentMinor)}',
                        ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    Text(
                      over
                          ? context.tr(
                              'Over by ${Money.format(-data.remainingMinor)}',
                              'বেশি হয়েছে ${Money.format(-data.remainingMinor)}',
                            )
                          : context.tr(
                              '${Money.format(data.remainingMinor)} left',
                              '${Money.format(data.remainingMinor)} বাকি',
                            ),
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
          child: Text(
            _phaseNote(context, data.phase),
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final budget in data.budgets)
          _BudgetTile(budget: budget, onTap: () => onTap(budget)),
        if (data.unbudgetedSpentMinor > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.tr(
                'Spent in categories without a budget: '
                    '${Money.format(data.unbudgetedSpentMinor)}',
                'বাজেট ছাড়া ক্যাটাগরিতে খরচ: '
                    '${Money.format(data.unbudgetedSpentMinor)}',
              ),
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
                          ? context.tr(
                              '${budget.categoryName} (archived)',
                              '${budget.categoryName} (আর্কাইভ করা)',
                            )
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
                      context.tr(
                        '${Money.format(budget.spentMinor)} of '
                            '${Money.format(budget.amountMinor)}',
                        '${Money.format(budget.amountMinor)}-এর মধ্যে '
                            '${Money.format(budget.spentMinor)}',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                  Text(
                    budget.isOver
                        ? context.tr(
                            'Over by ${Money.format(budget.overMinor)}',
                            'বেশি হয়েছে ${Money.format(budget.overMinor)}',
                          )
                        : context.tr(
                            '${Money.format(budget.remainingMinor)} left',
                            '${Money.format(budget.remainingMinor)} বাকি',
                          ),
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
              context.tr(
                'No budgets for ${month.label}',
                '${_monthLabel(context, month)}-এর জন্য বাজেট নেই',
              ),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Set a monthly limit for a category, for example Food, '
                    'and watch how much is left.',
                'একটি ক্যাটাগরির জন্য মাসিক সীমা ঠিক করুন, যেমন খাবার, '
                    'আর দেখুন কত বাকি থাকে।',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            if (unbudgetedSpentMinor > 0) ...[
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'Spent this month: ${Money.format(unbudgetedSpentMinor)}',
                  'এই মাসে খরচ: ${Money.format(unbudgetedSpentMinor)}',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add budget', 'বাজেট যোগ করুন')),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: canCopy ? onCopy : null,
              child: Text(
                context.tr(
                  "Copy last month's budgets",
                  'গত মাসের বাজেট কপি করুন',
                ),
              ),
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

/// Month name in Bangla in Bangla mode (Western digits stay).
String _monthLabel(BuildContext context, BudgetMonth month) => context.tr(
  month.label,
  '${const ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'][month.month - 1]} ${month.year}',
);

/// Bangla version of CopyBudgetsResult.describe (the domain builds English).
String _describeCopyBn(CopyBudgetsResult result, String fromLabel) {
  if (result.sourceCount == 0) {
    return '$fromLabel-এ কপি করার মতো বাজেট নেই।';
  }
  final parts = <String>[];
  if (result.copied == 0) {
    parts.add('$fromLabel থেকে কিছু কপি হয়নি।');
  } else {
    parts.add('$fromLabel থেকে ${result.copied}টি বাজেট কপি হয়েছে।');
  }
  if (result.skippedExisting > 0) {
    parts.add(
      'এই মাসে আগেই আছে বলে ${result.skippedExisting}টি বাদ দেওয়া হয়েছে '
      '(কিছু বদলানো হয়নি)।',
    );
  }
  if (result.skippedArchived > 0) {
    parts.add(
      'আর্কাইভ করা ক্যাটাগরির জন্য ${result.skippedArchived}টি বাদ দেওয়া হয়েছে।',
    );
  }
  return parts.join(' ');
}
