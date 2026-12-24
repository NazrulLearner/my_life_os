import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../data/task_repository.dart';
import '../../domain/task.dart';
import '../../domain/task_plan.dart';
import '../../domain/task_repeat.dart';
import '../providers/task_provider.dart';

/// The Planner tab: everything to do, grouped Overdue / Today /
/// Upcoming / No date / Done.
///
/// Quick-add at the top adds a task for today in one tap. The + button
/// opens the full form (date, time, priority, reminder). Tapping a task
/// edits it; the menu deletes it, with a confirmation first.
class PlannerScreen extends ConsumerStatefulWidget {
  const PlannerScreen({super.key});

  @override
  ConsumerState<PlannerScreen> createState() => _PlannerScreenState();
}

class _PlannerScreenState extends ConsumerState<PlannerScreen> {
  final _quickAddController = TextEditingController();
  bool _isQuickAdding = false;

  @override
  void dispose() {
    _quickAddController.dispose();
    super.dispose();
  }

  Future<void> _openForm([PlannerTask? task]) async {
    await context.push(AppRoutes.taskForm, extra: task);
    if (mounted) refreshTasks(ref);
  }

  Future<void> _quickAdd() async {
    final title = _quickAddController.text.trim();
    if (title.isEmpty || _isQuickAdding) return;
    setState(() => _isQuickAdding = true);
    try {
      await ref
          .read(taskRepositoryProvider)
          .add(title: title, dueDate: AppDates.today());
      _quickAddController.clear();
      refreshTasks(ref);
    } catch (error) {
      if (mounted) _showError(error, 'add the task');
    } finally {
      if (mounted) setState(() => _isQuickAdding = false);
    }
  }

  Future<void> _toggleDone(PlannerTask task, bool done) async {
    try {
      await ref.read(taskRepositoryProvider).setDone(task.id, done);
      refreshTasks(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              done ? 'Done: ${task.title}' : 'Reopened: ${task.title}',
            ),
          ),
        );
    } catch (error) {
      if (mounted) _showError(error, 'update the task');
    }
  }

  Future<void> _confirmDelete(PlannerTask task) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${task.title}"?'),
        content: Text(
          task.repeat == TaskRepeat.none
              ? 'This permanently deletes the task. This cannot be '
                    'undone. Tip: export a backup first '
                    '(Settings > Backup).'
              : 'This permanently deletes this occurrence only. '
                    'No next one will be created from it. This cannot '
                    'be undone.',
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
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(taskRepositoryProvider).delete(task.id);
      refreshTasks(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Task deleted')));
    } catch (error) {
      if (mounted) _showError(error, 'delete the task');
    }
  }

  void _showError(Object error, String action) {
    final message = error is InvalidTaskException
        ? error.message
        : ErrorText.friendly(error, action: action);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(tasksProvider);
    final today = AppDates.today();

    return Scaffold(
      appBar: AppBar(title: const Text('Planner')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: const Text('Add task'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _quickAddController,
              enabled: !_isQuickAdding,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _quickAdd(),
              decoration: InputDecoration(
                hintText: 'Quick add for today…',
                prefixIcon: const Icon(Icons.add_task_outlined),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Add for today',
                  onPressed: _isQuickAdding ? null : _quickAdd,
                ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          Expanded(
            child: tasks.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _ErrorState(
                message: ErrorText.friendly(error, action: 'load your tasks'),
                onRetry: () => ref.invalidate(tasksProvider),
              ),
              data: (items) {
                if (items.isEmpty) {
                  return _EmptyState(onAdd: () => _openForm());
                }
                final groups = TaskPlan.grouped(items, today);
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  children: [
                    for (final entry in groups.entries) ...[
                      _GroupHeader(group: entry.key, count: entry.value.length),
                      for (final task in entry.value) ...[
                        _TaskTile(
                          task: task,
                          group: entry.key,
                          today: today,
                          onTap: () => _openForm(task),
                          onToggleDone: (done) => _toggleDone(task, done),
                          onDelete: () => _confirmDelete(task),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group, required this.count});

  final TaskGroup group;
  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = group == TaskGroup.overdue
        ? theme.colorScheme.error
        : theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 8),
      child: Row(
        children: [
          Text(
            group.label,
            style: theme.textTheme.titleSmall?.copyWith(color: color),
          ),
          const SizedBox(width: 8),
          Text(
            '$count',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _TaskTile extends StatelessWidget {
  const _TaskTile({
    required this.task,
    required this.group,
    required this.today,
    required this.onTap,
    required this.onToggleDone,
    required this.onDelete,
  });

  final PlannerTask task;
  final TaskGroup group;
  final String today;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggleDone;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dueLabel = TaskPlan.dueLabel(task, today);
    final note = task.note;
    final repeatLabel = TaskRepeatPlan.label(task);
    final subtitleParts = <String>[
      ?dueLabel,
      if (repeatLabel != null) '↻ $repeatLabel',
      if (task.reminderDaily)
        'Reminder: every day until done'
      else if (task.reminderMinutesBefore != null)
        'Reminder: ${TaskReminderOptions.label(task.reminderMinutesBefore)}',
      if (note != null && note.isNotEmpty) note,
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: onTap,
        leading: Checkbox(
          value: task.isDone,
          onChanged: (value) => onToggleDone(value ?? false),
        ),
        title: Text(
          task.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: task.isDone
              ? TextStyle(
                  decoration: TextDecoration.lineThrough,
                  color: theme.colorScheme.onSurfaceVariant,
                )
              : null,
        ),
        subtitle: subtitleParts.isEmpty
            ? null
            : Text(
                subtitleParts.join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: group == TaskGroup.overdue
                    ? TextStyle(color: theme.colorScheme.error)
                    : null,
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (task.priority == TaskPriority.high && task.isOpen)
              Semantics(
                label: 'High priority',
                child: Icon(
                  Icons.flag,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
              ),
            if (task.priority == TaskPriority.low && task.isOpen)
              Semantics(
                label: 'Low priority',
                child: Icon(
                  Icons.flag_outlined,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            PopupMenuButton<String>(
              tooltip: 'Task options',
              onSelected: (value) {
                if (value == 'edit') onTap();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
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
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.checklist_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('No tasks yet', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Plan your day here: duty, extra work, errands, '
              'anything. Quick-add above for today, or use Add task '
              'for a date, time and reminder.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add your first task'),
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
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
