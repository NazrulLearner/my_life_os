import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../shared/services/reminder_scheduler.dart';
import '../../data/task_repository.dart';
import '../../domain/task.dart';
import '../../domain/task_plan.dart';
import '../providers/task_provider.dart';

/// Add a task, or edit one.
///
/// Date and time are both optional (no date = "someday"). A reminder
/// needs both, so its choices stay disabled until a date and a time are
/// chosen; clearing either turns the reminder off again.
class TaskFormScreen extends ConsumerStatefulWidget {
  const TaskFormScreen({super.key, this.task});

  final PlannerTask? task;

  @override
  ConsumerState<TaskFormScreen> createState() => _TaskFormScreenState();
}

class _TaskFormScreenState extends ConsumerState<TaskFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _noteController;

  DateTime? _dueDate;
  TimeOfDay? _dueTime;
  TaskPriority _priority = TaskPriority.normal;
  int? _reminderMinutesBefore;
  bool _isSaving = false;

  bool get _isEditing => widget.task != null;
  bool get _canRemind => _dueDate != null && _dueTime != null;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    _titleController = TextEditingController(text: task?.title ?? '');
    _noteController = TextEditingController(text: task?.note ?? '');
    if (task != null) {
      _dueDate = task.dueDate == null ? null : AppDates.fromDb(task.dueDate!);
      final time = task.dueTime;
      _dueTime = time == null
          ? null
          : TimeOfDay(
              hour: int.parse(time.substring(0, 2)),
              minute: int.parse(time.substring(3, 5)),
            );
      _priority = task.priority;
      _reminderMinutesBefore = task.reminderMinutesBefore;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // An overdue task being edited starts the picker on today; its old
    // past date can be kept by not touching the date button.
    final current = _dueDate;
    final initial = (current == null || current.isBefore(today))
        ? today
        : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Choose the due date',
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _dueTime ?? TimeOfDay.now(),
      helpText: 'Choose the due time',
    );
    if (picked != null) setState(() => _dueTime = picked);
  }

  void _clearDate() {
    setState(() {
      _dueDate = null;
      _reminderMinutesBefore = null;
    });
  }

  void _clearTime() {
    setState(() {
      _dueTime = null;
      _reminderMinutesBefore = null;
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(taskRepositoryProvider);
      final dueDate = _dueDate == null ? null : AppDates.toDb(_dueDate!);
      final dueTime = _dueTime == null
          ? null
          : TaskPlan.timeCode(_dueTime!.hour, _dueTime!.minute);
      final task = widget.task;
      if (task == null) {
        await repository.add(
          title: _titleController.text,
          note: _noteController.text,
          dueDate: dueDate,
          dueTime: dueTime,
          priority: _priority,
          reminderMinutesBefore: _reminderMinutesBefore,
        );
      } else {
        await repository.update(
          id: task.id,
          title: _titleController.text,
          note: _noteController.text,
          dueDate: dueDate,
          dueTime: dueTime,
          priority: _priority,
          reminderMinutesBefore: _reminderMinutesBefore,
        );
      }

      // Saving a task WITH a reminder is the moment to ask the phone
      // for notification permission, if it has not been granted yet.
      var reminderBlocked = false;
      if (_reminderMinutesBefore != null) {
        final permission = await ref
            .read(taskReminderServiceProvider)
            .requestPermission();
        reminderBlocked = permission != ReminderPermission.granted;
      }
      refreshTasks(ref);
      if (!mounted) return;
      if (reminderBlocked) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Task saved, but notifications are off for this app, so '
              'the reminder cannot appear. Allow notifications in the '
              'phone settings to use reminders.',
            ),
          ),
        );
      }
      context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is InvalidTaskException
          ? error.message
          : ErrorText.friendly(error, action: 'save the task');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _confirmDelete() async {
    final task = widget.task;
    if (task == null || _isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete "${task.title}"?'),
        content: const Text(
          'This permanently deletes the task. This cannot be undone. '
          'Tip: export a backup first (Settings > Backup).',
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
    setState(() => _isSaving = true);
    try {
      await ref.read(taskRepositoryProvider).delete(task.id);
      refreshTasks(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Task deleted')));
      context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is InvalidTaskException
          ? error.message
          : ErrorText.friendly(error, action: 'delete the task');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit task' : 'Add task'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete task',
              onPressed: _isSaving ? null : _confirmDelete,
            ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _titleController,
                enabled: !_isSaving,
                autofocus: !_isEditing,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 120,
                decoration: const InputDecoration(
                  labelText: 'What needs to be done?',
                  hintText: 'For example: Call the exchange house',
                  border: OutlineInputBorder(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Enter what needs to be done'
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _noteController,
                enabled: !_isSaving,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text('Due date (optional)', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickDate,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _dueDate == null
                            ? 'No date'
                            : AppDates.display(_dueDate!),
                      ),
                    ),
                  ),
                  if (_dueDate != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear date',
                      onPressed: _isSaving ? null : _clearDate,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Due time (optional)', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickTime,
                      icon: const Icon(Icons.schedule_outlined),
                      label: Text(
                        _dueTime == null
                            ? 'No time'
                            : TaskPlan.timeLabel(
                                TaskPlan.timeCode(
                                  _dueTime!.hour,
                                  _dueTime!.minute,
                                ),
                              ),
                      ),
                    ),
                  ),
                  if (_dueTime != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: 'Clear time',
                      onPressed: _isSaving ? null : _clearTime,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Priority', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final priority in TaskPriority.values)
                    ChoiceChip(
                      label: Text(priority.label),
                      selected: _priority == priority,
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _priority = priority),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Reminder', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (!_canRemind)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Choose a due date and a due time first, then a '
                    'reminder can be set.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('No reminder'),
                    selected: _reminderMinutesBefore == null,
                    onSelected: _isSaving
                        ? null
                        : (_) => setState(() => _reminderMinutesBefore = null),
                  ),
                  for (final minutes in TaskReminderOptions.minutes)
                    ChoiceChip(
                      label: Text(TaskReminderOptions.label(minutes)),
                      selected: _reminderMinutesBefore == minutes,
                      onSelected: (_isSaving || !_canRemind)
                          ? null
                          : (_) => setState(
                              () => _reminderMinutesBefore = minutes,
                            ),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_isEditing ? 'Save changes' : 'Save task'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
