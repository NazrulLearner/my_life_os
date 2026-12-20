import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../../planner/domain/task.dart';
import '../../../planner/domain/task_plan.dart';
import '../../../planner/presentation/providers/task_provider.dart';

/// "Today" on the home dashboard: how many open tasks need attention
/// (overdue + due today) and the next few of them. Tapping the card
/// opens the Planner tab.
class TodayTasksCard extends ConsumerWidget {
  const TodayTasksCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tasks = ref.watch(tasksProvider);
    final today = AppDates.today();

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => context.go(AppRoutes.planner),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.checklist_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Today',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Icon(Icons.chevron_right, color: theme.colorScheme.outline),
                ],
              ),
              const SizedBox(height: 12),
              tasks.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: LinearProgressIndicator(),
                ),
                error: (error, _) => Text(
                  ErrorText.friendly(error, action: 'load your tasks'),
                  style: theme.textTheme.bodyMedium,
                ),
                data: (items) => _body(context, items, today),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<PlannerTask> items, String today) {
    final theme = Theme.of(context);
    final attention = TaskPlan.attentionToday(items, today);
    final overdueCount = items
        .where((t) => TaskPlan.groupOf(t, today) == TaskGroup.overdue)
        .length;
    final todayCount = attention.length - overdueCount;

    if (attention.isEmpty) {
      return Text(
        'No tasks due today. Tap to plan your day.',
        style: theme.textTheme.bodyMedium,
      );
    }

    final summary = [
      if (todayCount > 0)
        '$todayCount ${todayCount == 1 ? 'task' : 'tasks'} due today',
      if (overdueCount > 0) '$overdueCount overdue',
    ].join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          summary,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: overdueCount > 0 ? theme.colorScheme.error : null,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        for (final task in attention.take(3))
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              children: [
                if (task.priority == TaskPriority.high)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: Icon(
                      Icons.flag,
                      size: 16,
                      color: theme.colorScheme.error,
                    ),
                  ),
                Expanded(
                  child: Text(
                    task.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                if (TaskPlan.dueLabel(task, today) != null)
                  Text(
                    TaskPlan.dueLabel(task, today)!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: TaskPlan.groupOf(task, today) == TaskGroup.overdue
                          ? theme.colorScheme.error
                          : theme.colorScheme.outline,
                    ),
                  ),
              ],
            ),
          ),
        if (attention.length > 3)
          Text(
            '+ ${attention.length - 3} more in Planner',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}
