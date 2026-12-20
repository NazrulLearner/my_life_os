import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/savings_repository.dart';
import '../../domain/savings_goal.dart';
import '../providers/finance_refresh.dart';
import '../providers/savings_provider.dart';
import '../widgets/finance_delete_actions.dart';
import 'savings_allocation_form_screen.dart';

/// One goal: progress, where its money is, and the history.
class SavingsGoalDetailScreen extends ConsumerStatefulWidget {
  const SavingsGoalDetailScreen({super.key, required this.goalId});

  final int goalId;

  @override
  ConsumerState<SavingsGoalDetailScreen> createState() =>
      _SavingsGoalDetailScreenState();
}

class _SavingsGoalDetailScreenState
    extends ConsumerState<SavingsGoalDetailScreen> {
  bool _isBusy = false;

  Future<void> _archive(GoalDetail detail) async {
    if (_isBusy) return;
    final goal = detail.goal;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Archive "${goal.name}"?'),
        content: Text(
          goal.savedMinor > 0
              ? 'The ${Money.format(goal.savedMinor)} set aside for this goal '
                    'will be released back to your accounts, and the goal will '
                    'be hidden. Its history is kept, and you can find it '
                    'again under "Archived goals" to unarchive or delete it.'
              : 'The goal will be hidden. Its history is kept, and you '
                    'can find it again under "Archived goals" to unarchive '
                    'or delete it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              goal.savedMinor > 0 ? 'Release and archive' : 'Archive',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await ref.read(savingsRepositoryProvider).archiveGoal(goal.id);
      invalidateSavingsData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      final message = error is InvalidSavingsException
          ? error.message
          : ErrorText.friendly(error, action: 'archive the goal');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _unarchive(GoalDetail detail) async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    try {
      await ref.read(savingsRepositoryProvider).unarchiveGoal(detail.goal.id);
      refreshAllFinanceData(ref);
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Goal "${detail.goal.name}" unarchived')),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is InvalidSavingsException
                ? error.message
                : ErrorText.friendly(error, action: 'unarchive the goal'),
          ),
        ),
      );
    }
  }

  Future<void> _delete(GoalDetail detail) async {
    if (_isBusy) return;
    final deleted = await confirmAndDeleteGoal(context, ref, detail.goal);
    if (deleted && mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(savingsGoalDetailProvider(widget.goalId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Savings goal'),
        actions: [
          if (detail.value != null) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: 'Edit goal',
              onPressed: _isBusy
                  ? null
                  : () => context.push(
                      AppRoutes.savingsGoalForm,
                      extra: detail.value!.goal,
                    ),
            ),
            if (detail.value!.goal.isArchived)
              IconButton(
                icon: const Icon(Icons.unarchive_outlined),
                tooltip: 'Unarchive goal',
                onPressed: _isBusy ? null : () => _unarchive(detail.value!),
              )
            else
              IconButton(
                icon: const Icon(Icons.archive_outlined),
                tooltip: 'Archive goal',
                onPressed: _isBusy ? null : () => _archive(detail.value!),
              ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete goal permanently',
              onPressed: _isBusy ? null : () => _delete(detail.value!),
            ),
          ],
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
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
                Text(
                  error is InvalidSavingsException
                      ? error.message
                      : ErrorText.friendly(error, action: 'load this goal'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(savingsGoalDetailProvider(widget.goalId)),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (data) => _Body(detail: data),
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.detail});

  final GoalDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final goal = detail.goal;
    final today = AppDates.today();
    final deadline = goal.deadlineLabel(today);
    final barColor = goal.isCompleted
        ? colors.income
        : theme.colorScheme.primary;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  goal.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                if (goal.note != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    goal.note!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(goal.savedMinor),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                Text(
                  'of ${Money.format(goal.targetMinor)} · ${goal.percent}%',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: goal.progress,
                    minHeight: 10,
                    color: barColor,
                    backgroundColor: barColor.withValues(alpha: 0.2),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        goal.isCompleted
                            ? 'Goal reached'
                            : '${Money.format(goal.remainingMinor)} to go',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: goal.isCompleted
                              ? colors.income
                              : theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    if (goal.targetDate != null)
                      Flexible(
                        child: Text(
                          deadline == null
                              ? 'Target ${AppDates.display(AppDates.fromDb(goal.targetDate!))}'
                              : '$deadline · ${AppDates.display(AppDates.fromDb(goal.targetDate!))}',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: goal.isOverdue(today)
                                ? colors.upcoming
                                : theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        if (goal.isArchived) ...[
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: const Text('This goal is archived'),
              subtitle: const Text(
                'Unarchive it (top right) to add or take out money again.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: goal.isArchived
                    ? null
                    : () => context.push(
                        AppRoutes.savingsAllocationForm,
                        extra: AllocationFormArgs(goal: goal, isRelease: false),
                      ),
                icon: const Icon(Icons.add),
                label: const Text('Add money'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: detail.byAccount.isEmpty || goal.isArchived
                    ? null
                    : () => context.push(
                        AppRoutes.savingsAllocationForm,
                        extra: AllocationFormArgs(
                          goal: goal,
                          isRelease: true,
                          savedByAccount: detail.byAccount,
                        ),
                      ),
                icon: const Icon(Icons.remove),
                label: const Text('Take out'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text('Where the money is', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (detail.byAccount.isEmpty)
          Text('Nothing set aside yet.', style: theme.textTheme.bodyMedium)
        else
          for (final item in detail.byAccount)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(
                item.accountName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                Money.format(item.savedMinor),
                style: theme.textTheme.titleSmall,
              ),
            ),
        const SizedBox(height: 24),
        Text('History', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (detail.allocations.isEmpty)
          Text('No records yet.', style: theme.textTheme.bodyMedium)
        else
          for (final item in detail.allocations)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor:
                    (item.isRelease ? colors.transfer : colors.income)
                        .withValues(alpha: 0.14),
                foregroundColor: item.isRelease
                    ? colors.transfer
                    : colors.income,
                child: Icon(item.isRelease ? Icons.remove : Icons.add),
              ),
              title: Text(
                item.isRelease
                    ? 'Taken out · ${item.accountName}'
                    : 'Set aside · ${item.accountName}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                item.note == null
                    ? AppDates.display(AppDates.fromDb(item.occurredOn))
                    : '${AppDates.display(AppDates.fromDb(item.occurredOn))} · ${item.note}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${item.isRelease ? '-' : '+'}'
                    '${Money.format(item.absoluteMinor)}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: item.isRelease ? colors.transfer : colors.income,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete this record',
                    onPressed: () =>
                        confirmAndDeleteAllocation(context, ref, item),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}
