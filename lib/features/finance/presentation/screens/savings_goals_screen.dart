import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../domain/savings_goal.dart';
import '../../domain/savings_plan.dart';
import '../providers/finance_refresh.dart';
import '../providers/savings_provider.dart';
import '../widgets/finance_delete_actions.dart';

/// The Savings Dashboard: overall progress, the combined daily target and
/// every goal with its own daily / weekly / monthly plan.
class SavingsGoalsScreen extends ConsumerWidget {
  const SavingsGoalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals = ref.watch(savingsGoalsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Savings')),
      body: goals.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: ErrorText.friendly(error, action: 'load savings goals'),
          onRetry: () => ref.invalidate(savingsGoalsProvider),
        ),
        // Archived goals stay visible below, even with no active goal,
        // so archiving never makes a goal disappear.
        data: (list) => list.isEmpty
            ? ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  _EmptyState(
                    onAdd: () => context.push(AppRoutes.savingsGoalForm),
                  ),
                  const _ArchivedGoalsSection(),
                ],
              )
            : _Dashboard(
                summary: SavingsSummary.from(list, AppDates.today()),
                today: AppDates.today(),
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.savingsGoalForm),
        icon: const Icon(Icons.add),
        label: const Text('Add goal'),
      ),
    );
  }
}

class _Dashboard extends StatelessWidget {
  const _Dashboard({required this.summary, required this.today});

  final SavingsSummary summary;
  final String today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        _SummaryCard(summary: summary),
        const SizedBox(height: 8),
        const _ReminderStatusChip(),
        const SizedBox(height: 8),
        for (final item in summary.active) _GoalTile(item: item, today: today),
        if (summary.completed.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
            child: Text(
              'Completed (${summary.completedCount})',
              style: theme.textTheme.titleSmall,
            ),
          ),
          for (final item in summary.completed)
            _GoalTile(item: item, today: today),
        ],
        const _ArchivedGoalsSection(),
      ],
    );
  }
}

/// Archived goals, with Unarchive and Delete. Tap one to see its
/// history. Archiving hides a goal, but it is always findable here.
class _ArchivedGoalsSection extends ConsumerWidget {
  const _ArchivedGoalsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archived = ref.watch(archivedSavingsGoalsProvider);
    if (archived.hasError) {
      return ArchivedErrorRow(
        label: 'archived goals',
        onRetry: () => ref.invalidate(archivedSavingsGoalsProvider),
      );
    }
    final list = archived.value ?? const <SavingsGoal>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
          child: Text(
            'Archived goals (${list.length})',
            style: theme.textTheme.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            'Hidden from the list above. Unarchive to use one again, '
            'or delete it permanently.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final goal in list)
          Card(
            child: ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: Text(
                goal.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                'Target ${Money.format(goal.targetMinor)} · '
                'saved ${Money.format(goal.savedMinor)}',
              ),
              onTap: () =>
                  context.push(AppRoutes.savingsGoalDetail, extra: goal.id),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.unarchive_outlined),
                    tooltip: 'Unarchive',
                    onPressed: () => _unarchive(context, ref, goal),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: 'Delete permanently',
                    onPressed: () => confirmAndDeleteGoal(context, ref, goal),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _unarchive(
    BuildContext context,
    WidgetRef ref,
    SavingsGoal goal,
  ) async {
    try {
      await ref.read(savingsRepositoryProvider).unarchiveGoal(goal.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Goal "${goal.name}" unarchived')));
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ErrorText.friendly(error, action: 'unarchive the goal'),
          ),
        ),
      );
    }
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final SavingsSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onColor = theme.colorScheme.onPrimaryContainer;
    final hasActive = summary.active.isNotEmpty;

    final notes = <String>[
      if (summary.overdueCount > 0)
        '${summary.overdueCount} overdue ${summary.overdueCount == 1 ? 'goal needs' : 'goals need'} a new deadline.',
      if (summary.noDeadlineCount > 0)
        '${summary.noDeadlineCount} ${summary.noDeadlineCount == 1 ? 'goal has' : 'goals have'} no deadline yet. Edit it to add one.',
    ];

    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Total saved',
              style: theme.textTheme.labelLarge?.copyWith(color: onColor),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                Money.format(summary.totalSavedMinor),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: onColor,
                ),
              ),
            ),
            if (hasActive) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: summary.progress,
                  minHeight: 8,
                  color: theme.colorScheme.primary,
                  backgroundColor: theme.colorScheme.primary.withValues(
                    alpha: 0.18,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${summary.percent}% of ${Money.format(summary.totalTargetMinor)}'
                ' · ${Money.format(summary.remainingMinor)} remaining',
                style: theme.textTheme.bodySmall?.copyWith(color: onColor),
              ),
              const Divider(height: 24),
              Text(
                'Save per day (all goals)',
                style: theme.textTheme.labelLarge?.copyWith(color: onColor),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money.format(summary.combinedDailyMinor),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: onColor,
                  ),
                ),
              ),
              Text(
                summary.plannedGoalCount == 0
                    ? 'No goal has a daily target right now.'
                    : 'Adds up the daily target of ${summary.plannedGoalCount} '
                          '${summary.plannedGoalCount == 1 ? 'goal' : 'goals'}.',
                style: theme.textTheme.bodySmall?.copyWith(color: onColor),
              ),
            ] else ...[
              const SizedBox(height: 4),
              Text(
                'All your goals are completed.',
                style: theme.textTheme.bodySmall?.copyWith(color: onColor),
              ),
            ],
            for (final note in notes) ...[
              const SizedBox(height: 6),
              Text(
                note,
                style: theme.textTheme.bodySmall?.copyWith(color: onColor),
              ),
            ],
            const SizedBox(height: 6),
            Text(
              'Planning figures only. This money stays inside your accounts.',
              style: theme.textTheme.bodySmall?.copyWith(color: onColor),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shows whether the daily reminder is on. Control stays in Settings.
class _ReminderStatusChip extends ConsumerWidget {
  const _ReminderStatusChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(savingsReminderSettingsProvider).value;
    final label = settings == null
        ? 'Daily reminder'
        : settings.enabled
        ? 'Daily reminder on · ${settings.timeLabel}'
        : 'Daily reminder off';

    return Align(
      alignment: Alignment.centerLeft,
      child: ActionChip(
        avatar: Icon(
          settings?.enabled == true
              ? Icons.notifications_active_outlined
              : Icons.notifications_off_outlined,
          size: 18,
        ),
        label: Text(label),
        onPressed: () => context.push(AppRoutes.savingsReminderSettings),
      ),
    );
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({required this.item, required this.today});

  final GoalWithPlan item;
  final String today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final goal = item.goal;
    final plan = item.plan;
    final deadline = goal.targetDate == null
        ? null
        : AppDates.display(AppDates.fromDb(goal.targetDate!));
    final barColor = goal.isCompleted
        ? colors.income
        : theme.colorScheme.primary;
    final statusColor = switch (plan.status) {
      GoalStatus.completed => colors.income,
      GoalStatus.overdue => colors.expense,
      GoalStatus.dueToday => colors.upcoming,
      _ => theme.colorScheme.onSurfaceVariant,
    };

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => context.push(AppRoutes.savingsGoalDetail, extra: goal.id),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      goal.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    plan.statusLabel,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: goal.progress,
                  minHeight: 8,
                  color: barColor,
                  backgroundColor: barColor.withValues(alpha: 0.18),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${Money.format(goal.savedMinor)} of '
                '${Money.format(goal.targetMinor)} · ${goal.percent}%',
                style: theme.textTheme.bodySmall,
              ),
              if (!goal.isCompleted)
                Text(
                  'Remaining ${Money.format(goal.remainingMinor)}',
                  style: theme.textTheme.bodySmall,
                ),
              if (deadline != null)
                Text(
                  [
                    'Deadline $deadline',
                    if (goal.deadlineLabel(today) != null)
                      goal.deadlineLabel(today)!,
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: plan.status == GoalStatus.overdue
                        ? colors.expense
                        : null,
                  ),
                ),
              if (plan.hasTargets) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    _Target(label: 'Daily', minor: plan.dailyMinor!),
                    _Target(label: 'Weekly', minor: plan.weeklyMinor!),
                    _Target(label: 'Monthly', minor: plan.monthlyMinor!),
                  ],
                ),
              ] else if (plan.status == GoalStatus.overdue)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'The deadline has passed. Edit the goal to set a new one.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.expense,
                    ),
                  ),
                )
              else if (plan.status == GoalStatus.noDeadline)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Edit the goal to add a deadline and get a daily target.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Target extends StatelessWidget {
  const _Target({required this.label, required this.minor});

  final String label;
  final int minor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.labelSmall),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Money.format(minor),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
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
              Icons.flag_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('No savings goals yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'Create a goal, like an emergency fund, then set money aside '
              'for it from your accounts.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add goal'),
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
