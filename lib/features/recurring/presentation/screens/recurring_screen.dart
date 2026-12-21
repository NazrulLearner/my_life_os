import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/domain/budget.dart';
import '../../../finance/domain/budget_month.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../finance/presentation/providers/budget_provider.dart';
import '../../../finance/presentation/providers/category_provider.dart';
import '../../../finance/presentation/screens/budget_form_screen.dart';
import '../../domain/recurring.dart';
import '../providers/recurring_provider.dart';
import '../widgets/confirm_occurrence_sheet.dart';

/// Recurring income/expense, ASK FIRST: pending confirmations at the
/// top ("Salary expected this month — received?", "Room rent due in
/// 3 days"), then the monthly Food budget, then the rules. Nothing
/// posts without his tap on Confirm.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(recurringOverviewProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Recurring')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push(AppRoutes.recurringRuleForm);
          ref.invalidate(recurringOverviewProvider);
        },
        icon: const Icon(Icons.add),
        label: const Text('Add recurring'),
      ),
      body: overview.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorBody(
          message: ErrorText.friendly(error, action: 'load recurring'),
          onRetry: () => ref.invalidate(recurringOverviewProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(recurringOverviewProvider);
            ref.invalidate(budgetSummaryProvider);
            await ref.read(recurringOverviewProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data.attention.isNotEmpty) ...[
                        _SectionTitle(
                          'Waiting for you (${data.attention.length})',
                        ),
                        for (final item in data.attention)
                          _PendingCard(item: item, today: data.today),
                        const SizedBox(height: 8),
                      ],
                      if (data.snoozed.isNotEmpty) ...[
                        const _SectionTitle('Remind me later'),
                        for (final item in data.snoozed)
                          _PendingCard(item: item, today: data.today),
                        const SizedBox(height: 8),
                      ],
                      const _FoodBudgetCard(),
                      const SizedBox(height: 16),
                      const _SectionTitle('Monthly rules'),
                      if (data.rules.isEmpty)
                        const _EmptyRules()
                      else
                        for (final rule in data.rules)
                          _RuleTile(
                            rule: rule,
                            current: data.currentByRuleId[rule.id],
                            today: data.today,
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class _EmptyRules extends StatelessWidget {
  const _EmptyRules();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'No recurring rules yet',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add Salary (amount and day vary — the app asks each '
              'month and you enter the real amount when it arrives) '
              'or Room rent (fixed day, reminded before). Nothing '
              'ever posts by itself; the app asks first.',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push(AppRoutes.recurringRuleForm),
              icon: const Icon(Icons.add),
              label: const Text('Add recurring'),
            ),
          ],
        ),
      ),
    );
  }
}

/// One pending month: the question, Confirm / Skip / Remind later.
class _PendingCard extends ConsumerStatefulWidget {
  const _PendingCard({required this.item, required this.today});

  final RecurringItem item;
  final String today;

  @override
  ConsumerState<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends ConsumerState<_PendingCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      refreshRecurringData(ref);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'update this')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    final overdue = RecurringMath.isOverdue(item, widget.today);
    final snoozedUntil = item.occurrence.snoozedUntil;
    final isSnoozed =
        snoozedUntil != null && snoozedUntil.compareTo(widget.today) > 0;
    return Card(
      color: overdue && !isSnoozed
          ? theme.colorScheme.errorContainer
          : theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  item.rule.kind == TransactionType.income
                      ? Icons.arrow_downward
                      : Icons.arrow_upward,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    RecurringMath.confirmQuestion(item, widget.today),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                RecurringMath.pendingLabel(item, widget.today),
                if (item.rule.amountMinor != null)
                  'Expected ${Money.format(item.rule.amountMinor!)}',
                if (item.rule.amountVaries) 'Amount varies',
                if (isSnoozed)
                  'Reminding again '
                      '${AppDates.display(AppDates.fromDb(snoozedUntil))}',
              ].join(' · '),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => showConfirmOccurrenceSheet(
                          context,
                          ref,
                          item: item,
                        ),
                  child: Text(
                    item.rule.kind == TransactionType.income
                        ? 'Yes, received'
                        : 'Yes, paid',
                  ),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => ref
                              .read(recurringRepositoryProvider)
                              .snooze(item.occurrence.id),
                          'OK, reminding in 3 days.',
                        ),
                  child: const Text('Remind later'),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => ref
                              .read(recurringRepositoryProvider)
                              .skip(item.occurrence.id),
                          '${item.rule.title} skipped for '
                          '${RecurringMath.monthLabel(item.occurrence.period)}.',
                        ),
                  child: const Text('Skip this month'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Monthly Food budget: daily market shopping adds up against it.
/// Budgets are per month in this app (with "copy last month"), so
/// this card surfaces the current month, offers a one-tap repeat of
/// last month's Food budget, and shows last month's final total.
class _FoodBudgetCard extends ConsumerStatefulWidget {
  const _FoodBudgetCard();

  @override
  ConsumerState<_FoodBudgetCard> createState() => _FoodBudgetCardState();
}

class _FoodBudgetCardState extends ConsumerState<_FoodBudgetCard> {
  bool _busy = false;

  Future<void> _repeatLastMonth(Budget lastFood, BudgetMonth month) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(budgetRepositoryProvider)
          .add(
            month: month,
            categoryId: lastFood.categoryId,
            amountMinor: lastFood.amountMinor,
          );
      ref.invalidate(budgetSummaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Food budget for ${month.label} set to '
              '${Money.format(lastFood.amountMinor)}.',
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ErrorText.friendly(error, action: 'repeat the Food budget'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = BudgetMonth.fromDate(DateTime.now());
    final current = ref.watch(budgetSummaryProvider(month));
    final previousMonth = month.previous;
    final previous = previousMonth == null
        ? null
        : ref.watch(budgetSummaryProvider(previousMonth));
    final categories = ref.watch(categoriesProvider);

    final food = current.value == null
        ? null
        : RecurringMath.foodBudget(current.value!.budgets);
    final lastFood = previous?.value == null
        ? null
        : RecurringMath.foodBudget(previous!.value!.budgets);

    int? foodCategoryId;
    for (final category in categories.value ?? const []) {
      if (category.kind == TransactionType.expense &&
          category.name.trim().toLowerCase() == 'food') {
        foodCategoryId = category.id;
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.restaurant_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Food budget · ${month.label}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push(AppRoutes.budgets),
                  child: const Text('Budgets'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (current.isLoading)
              const LinearProgressIndicator()
            else if (food != null) ...[
              Text(RecurringMath.foodBudgetLabel(food)),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: food.progress,
                color: food.isOver ? theme.colorScheme.error : null,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                'Daily market shopping adds up here. '
                '${food.percentUsed}% of the month budget used.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ] else ...[
              const Text(
                'No Food budget for this month yet. Set one and your '
                'daily market shopping will add up against it, with '
                'the month total at the end.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (lastFood != null)
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _repeatLastMonth(lastFood, month),
                      child: Text(
                        'Repeat last month '
                        '(${Money.format(lastFood.amountMinor)})',
                      ),
                    ),
                  OutlinedButton(
                    onPressed: () => context.push(
                      AppRoutes.budgetForm,
                      extra: BudgetFormArgs(
                        month: month,
                        initialCategoryId: foodCategoryId,
                      ),
                    ),
                    child: const Text('Set Food budget'),
                  ),
                ],
              ),
            ],
            if (lastFood != null && previousMonth != null) ...[
              const SizedBox(height: 10),
              Text(
                'Last month (${previousMonth.label}): spent '
                '${Money.format(lastFood.spentMinor)} of '
                '${Money.format(lastFood.amountMinor)}'
                '${lastFood.isOver ? ' · over by ${Money.format(lastFood.overMinor)}' : ''}.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RuleTile extends ConsumerWidget {
  const _RuleTile({
    required this.rule,
    required this.current,
    required this.today,
  });

  final RecurringRule rule;
  final RecurringOccurrence? current;
  final String today;

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
    String done,
  ) async {
    try {
      await action();
      refreshRecurringData(ref);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ErrorText.friendly(error, action: 'update this')),
          ),
        );
      }
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${rule.title}"?'),
        content: const Text(
          'The rule and its pending months will be removed, so the app '
          'will stop asking. Money already confirmed stays in your '
          'transactions and balances.\n\nThis cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _run(
      context,
      ref,
      () => ref.read(recurringRepositoryProvider).deleteRule(rule.id),
      '"${rule.title}" deleted.',
    );
  }

  String _currentStatus() {
    final occurrence = current;
    if (!rule.isActive) return 'Paused — not asking';
    if (occurrence == null) return 'Asking from this month';
    switch (occurrence.status) {
      case OccurrenceStatus.pending:
        return RecurringMath.pendingLabel(
          RecurringItem(rule: rule, occurrence: occurrence),
          today,
        );
      case OccurrenceStatus.confirmed:
        final amount = occurrence.confirmedAmountMinor;
        final on = occurrence.confirmedOn;
        return 'Confirmed this month'
            '${amount == null ? '' : ': ${Money.format(amount)}'}'
            '${on == null ? '' : ' on ${AppDates.display(AppDates.fromDb(on))}'}'
            '${occurrence.confirmedAccountName == null ? '' : ' · ${occurrence.confirmedAccountName}'}';
      case OccurrenceStatus.skipped:
        return 'Skipped this month';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final occurrence = current;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(
            rule.kind == TransactionType.income
                ? Icons.arrow_downward
                : Icons.arrow_upward,
          ),
        ),
        title: Text(
          rule.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            rule.kind.label,
            if (rule.amountMinor != null) Money.format(rule.amountMinor!),
            if (rule.amountVaries) 'amount varies',
            if (rule.dayOfMonth != null) 'day ${rule.dayOfMonth}',
            if (rule.isFlexibleDay) 'any day',
            if (rule.categoryName != null) rule.categoryName!,
            if (rule.accountName != null) rule.accountName!,
            RecurringMath.nextExpectedLabel(rule, occurrence, today),
            _currentStatus(),
          ].join(' · '),
        ),
        isThreeLine: true,
        onTap: () async {
          await context.push(AppRoutes.recurringRuleForm, extra: rule);
          ref.invalidate(recurringOverviewProvider);
        },
        trailing: PopupMenuButton<String>(
          onSelected: (value) async {
            final repository = ref.read(recurringRepositoryProvider);
            switch (value) {
              case 'edit':
                await context.push(AppRoutes.recurringRuleForm, extra: rule);
                ref.invalidate(recurringOverviewProvider);
              case 'pause':
                await _run(
                  context,
                  ref,
                  () => repository.setActive(rule.id, false),
                  '"${rule.title}" paused.',
                );
              case 'resume':
                await _run(
                  context,
                  ref,
                  () => repository.setActive(rule.id, true),
                  '"${rule.title}" resumed.',
                );
              case 'unskip':
                if (occurrence != null) {
                  await _run(
                    context,
                    ref,
                    () => repository.unskip(occurrence.id),
                    '"${rule.title}" will ask again this month.',
                  );
                }
              case 'undo':
                if (occurrence != null) {
                  await _run(
                    context,
                    ref,
                    () => repository.undoConfirmation(occurrence.id),
                    'Confirmation undone. The posted transaction was '
                    'removed and this month asks again.',
                  );
                }
              case 'delete':
                await _delete(context, ref);
            }
          },
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'edit', child: Text('Edit')),
            if (rule.isActive)
              const PopupMenuItem(value: 'pause', child: Text('Pause'))
            else
              const PopupMenuItem(value: 'resume', child: Text('Resume')),
            if (occurrence?.status == OccurrenceStatus.skipped)
              const PopupMenuItem(
                value: 'unskip',
                child: Text('Undo skip (ask again)'),
              ),
            if (occurrence?.status == OccurrenceStatus.confirmed)
              const PopupMenuItem(
                value: 'undo',
                child: Text('Undo confirmation'),
              ),
            const PopupMenuItem(value: 'delete', child: Text('Delete')),
          ],
        ),
      ),
    );
  }
}
