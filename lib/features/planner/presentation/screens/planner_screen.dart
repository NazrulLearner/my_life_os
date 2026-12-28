import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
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
              done
                  ? context.tr('Done: ${task.title}', 'সম্পন্ন: ${task.title}')
                  : context.tr(
                      'Reopened: ${task.title}',
                      'আবার খোলা হয়েছে: ${task.title}',
                    ),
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
        title: Text(
          dialogContext.tr(
            'Delete "${task.title}"?',
            '"${task.title}" মুছে ফেলবেন?',
          ),
        ),
        content: Text(
          task.repeat == TaskRepeat.none
              ? dialogContext.tr(
                  'This permanently deletes the task. This cannot be '
                      'undone. Tip: export a backup first '
                      '(Settings > Backup).',
                  'এতে কাজটি স্থায়ীভাবে মুছে যাবে। এটি আর ফেরত '
                      'আনা যাবে না। পরামর্শ: আগে একটি ব্যাকআপ '
                      'রপ্তানি করুন (সেটিংস > ব্যাকআপ)।',
                )
              : dialogContext.tr(
                  'This permanently deletes this occurrence only. '
                      'No next one will be created from it. This cannot '
                      'be undone.',
                  'এতে শুধু এইবারের কাজটি স্থায়ীভাবে মুছে যাবে। '
                      'এটি থেকে পরেরটি আর তৈরি হবে না। এটি আর '
                      'ফেরত আনা যাবে না।',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Delete', 'মুছে ফেলুন')),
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
        ..showSnackBar(
          SnackBar(
            content: Text(context.tr('Task deleted', 'কাজ মুছে ফেলা হয়েছে')),
          ),
        );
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
      appBar: AppBar(title: Text(context.tr('Planner', 'পরিকল্পনা'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add task', 'কাজ যোগ করুন')),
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
                hintText: context.tr(
                  'Quick add for today…',
                  'আজকের জন্য দ্রুত যোগ করুন…',
                ),
                prefixIcon: const Icon(Icons.add_task_outlined),
                suffixIcon: IconButton(
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: context.tr('Add for today', 'আজকের জন্য যোগ করুন'),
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
            _groupLabel(context, group),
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
    final dueLabel = _dueLabel(context, task, today);
    final note = task.note;
    final repeatLabel = _repeatLabel(context, task);
    final subtitleParts = <String>[
      ?dueLabel,
      if (repeatLabel != null) '↻ $repeatLabel',
      if (task.reminderDaily)
        context.tr(
          'Reminder: every day until done',
          'রিমাইন্ডার: শেষ না হওয়া পর্যন্ত প্রতিদিন',
        )
      else if (task.reminderMinutesBefore != null)
        context.tr(
          'Reminder: ${TaskReminderOptions.label(task.reminderMinutesBefore)}',
          'রিমাইন্ডার: ${_reminderLabel(context, task.reminderMinutesBefore)}',
        ),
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
                label: context.tr('High priority', 'উচ্চ অগ্রাধিকার'),
                child: Icon(
                  Icons.flag,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
              ),
            if (task.priority == TaskPriority.low && task.isOpen)
              Semantics(
                label: context.tr('Low priority', 'কম অগ্রাধিকার'),
                child: Icon(
                  Icons.flag_outlined,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            PopupMenuButton<String>(
              tooltip: context.tr('Task options', 'কাজের বিকল্প'),
              onSelected: (value) {
                if (value == 'edit') onTap();
                if (value == 'delete') onDelete();
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(context.tr('Edit', 'সম্পাদনা')),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(context.tr('Delete', 'মুছে ফেলুন')),
                ),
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
            Text(
              context.tr('No tasks yet', 'এখনো কোনো কাজ নেই'),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Plan your day here: duty, extra work, errands, '
                    'anything. Quick-add above for today, or use Add task '
                    'for a date, time and reminder.',
                'এখানে আপনার দিনের পরিকল্পনা করুন: ডিউটি, বাড়তি কাজ, '
                    'বাইরের কাজ, যেকোনো কিছু। আজকের জন্য উপরে দ্রুত যোগ '
                    'করুন, অথবা তারিখ, সময় ও রিমাইন্ডারের জন্য '
                    '"কাজ যোগ করুন" ব্যবহার করুন।',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(
                context.tr('Add your first task', 'আপনার প্রথম কাজটি যোগ করুন'),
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
            const Icon(Icons.error_outline, size: 48),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Group heading in the chosen language (the domain label is English).
String _groupLabel(BuildContext context, TaskGroup group) => switch (group) {
  TaskGroup.overdue => context.tr('Overdue', 'মেয়াদ পেরিয়েছে'),
  TaskGroup.today => context.tr('Today', 'আজ'),
  TaskGroup.upcoming => context.tr('Upcoming', 'আসন্ন'),
  TaskGroup.noDate => context.tr('No date', 'তারিখ নেই'),
  TaskGroup.done => context.tr('Done', 'সম্পন্ন'),
};

/// [TaskPlan.dueLabel] with Today/Tomorrow/Yesterday translated.
/// Dates and times keep Western digits and the English month
/// abbreviation from [AppDates.display].
String? _dueLabel(BuildContext context, PlannerTask task, String today) {
  final due = task.dueDate;
  if (due == null) return null;
  final english = TaskPlan.dueLabel(task, today)!;
  final days = AppDates.daysBetween(today, due);
  final banglaDay = switch (days) {
    0 => 'আজ',
    1 => 'আগামীকাল',
    -1 => 'গতকাল',
    _ => null,
  };
  if (banglaDay == null) return english;
  final time = task.dueTime;
  final bangla = time == null
      ? banglaDay
      : '$banglaDay · ${TaskPlan.timeLabel(time)}';
  return context.tr(english, bangla);
}

/// [TaskRepeatPlan.label] translated.
String? _repeatLabel(BuildContext context, PlannerTask task) {
  final english = TaskRepeatPlan.label(task);
  if (english == null) return null;
  final interval = task.repeatInterval;
  final base = switch ((task.repeat, interval <= 1)) {
    (TaskRepeat.daily, true) => 'প্রতিদিন',
    (TaskRepeat.daily, false) => 'প্রতি $interval দিনে',
    (TaskRepeat.weekly, true) => 'প্রতি সপ্তাহে',
    (TaskRepeat.weekly, false) => 'প্রতি $interval সপ্তাহে',
    (TaskRepeat.monthly, true) => 'প্রতি মাসে',
    (TaskRepeat.monthly, false) => 'প্রতি $interval মাসে',
    (TaskRepeat.yearly, true) => 'প্রতি বছরে',
    (TaskRepeat.yearly, false) => 'প্রতি $interval বছরে',
    (TaskRepeat.none, _) => '',
  };
  final until = task.repeatUntilDate;
  final String bangla;
  if (until != null) {
    bangla = '$base · ${AppDates.display(AppDates.fromDb(until))} পর্যন্ত';
  } else if (task.repeatMaxCount != null) {
    bangla = '$base · ${task.repeatMaxCount} বার';
  } else {
    bangla = base;
  }
  return context.tr(english, bangla);
}

/// [TaskReminderOptions.label] translated.
String _reminderLabel(BuildContext context, int? minutesBefore) =>
    switch (minutesBefore) {
      null => context.tr('No reminder', 'রিমাইন্ডার নেই'),
      0 => context.tr('At the time', 'ঠিক সময়ে'),
      15 => context.tr('15 min before', '15 মিনিট আগে'),
      60 => context.tr('1 hour before', '1 ঘণ্টা আগে'),
      1440 => context.tr('1 day before', '1 দিন আগে'),
      _ => context.tr('$minutesBefore min before', '$minutesBefore মিনিট আগে'),
    };
