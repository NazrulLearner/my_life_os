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
  bool _reminderDaily = false;
  TaskRepeat _repeat = TaskRepeat.none;
  int _repeatInterval = 1;
  // 'never' | 'date' | 'count'
  String _repeatEnd = 'never';
  DateTime? _repeatUntil;
  final _repeatCountController = TextEditingController(text: '10');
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
      _reminderDaily = task.reminderDaily;
      _repeat = task.repeat;
      _repeatInterval = task.repeatInterval;
      if (task.repeatUntilDate != null) {
        _repeatEnd = 'date';
        _repeatUntil = AppDates.fromDb(task.repeatUntilDate!);
      } else if (task.repeatMaxCount != null) {
        _repeatEnd = 'count';
        _repeatCountController.text = '${task.repeatMaxCount}';
      }
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _noteController.dispose();
    _repeatCountController.dispose();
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
      _reminderDaily = false;
      _repeat = TaskRepeat.none;
    });
  }

  void _clearTime() {
    setState(() {
      _dueTime = null;
      _reminderMinutesBefore = null;
      _reminderDaily = false;
    });
  }

  Future<void> _pickRepeatUntil() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = (_repeatUntil == null || _repeatUntil!.isBefore(today))
        ? (_dueDate != null && _dueDate!.isAfter(today) ? _dueDate! : today)
        : _repeatUntil!;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Repeat until this date',
    );
    if (picked != null) setState(() => _repeatUntil = picked);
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
          reminderDaily: _reminderDaily,
          repeat: _repeat,
          repeatInterval: _repeatInterval,
          repeatUntilDate: _repeat != TaskRepeat.none && _repeatEnd == 'date'
              ? (_repeatUntil == null ? null : AppDates.toDb(_repeatUntil!))
              : null,
          repeatMaxCount: _repeat != TaskRepeat.none && _repeatEnd == 'count'
              ? int.tryParse(_repeatCountController.text.trim())
              : null,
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
          reminderDaily: _reminderDaily,
          repeat: _repeat,
          repeatInterval: _repeatInterval,
          repeatUntilDate: _repeat != TaskRepeat.none && _repeatEnd == 'date'
              ? (_repeatUntil == null ? null : AppDates.toDb(_repeatUntil!))
              : null,
          repeatMaxCount: _repeat != TaskRepeat.none && _repeatEnd == 'count'
              ? int.tryParse(_repeatCountController.text.trim())
              : null,
        );
      }

      // Saving a task WITH a reminder is the moment to ask the phone
      // for notification permission, if it has not been granted yet.
      var reminderBlocked = false;
      if (_reminderMinutesBefore != null || _reminderDaily) {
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
                    selected: _reminderMinutesBefore == null && !_reminderDaily,
                    onSelected: _isSaving
                        ? null
                        : (_) => setState(() {
                            _reminderMinutesBefore = null;
                            _reminderDaily = false;
                          }),
                  ),
                  ChoiceChip(
                    label: const Text('Every day until done'),
                    selected: _reminderDaily,
                    onSelected: (_isSaving || !_canRemind)
                        ? null
                        : (_) => setState(() {
                            _reminderDaily = true;
                            _reminderMinutesBefore = null;
                          }),
                  ),
                  for (final minutes in TaskReminderOptions.minutes)
                    ChoiceChip(
                      label: Text(TaskReminderOptions.label(minutes)),
                      selected: _reminderMinutesBefore == minutes,
                      onSelected: (_isSaving || !_canRemind)
                          ? null
                          : (_) => setState(() {
                              _reminderMinutesBefore = minutes;
                              _reminderDaily = false;
                            }),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Repeat', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              if (_dueDate == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Choose a due date first: that is the first day '
                    'the task happens, then it can repeat.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final repeat in TaskRepeat.values)
                    ChoiceChip(
                      label: Text(repeat.label),
                      selected: _repeat == repeat,
                      onSelected:
                          (_isSaving ||
                              (repeat != TaskRepeat.none && _dueDate == null))
                          ? null
                          : (_) => setState(() => _repeat = repeat),
                    ),
                ],
              ),
              if (_repeat != TaskRepeat.none) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    const Text('Every'),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      tooltip: 'Less often',
                      onPressed: _isSaving || _repeatInterval <= 1
                          ? null
                          : () => setState(() => _repeatInterval--),
                    ),
                    Text(
                      '$_repeatInterval',
                      style: theme.textTheme.titleMedium,
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline),
                      tooltip: 'More often',
                      onPressed: _isSaving || _repeatInterval >= 365
                          ? null
                          : () => setState(() => _repeatInterval++),
                    ),
                    Text(
                      _repeatInterval == 1
                          ? _repeat.unitPlural.substring(
                              0,
                              _repeat.unitPlural.length - 1,
                            )
                          : _repeat.unitPlural,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text('Ends', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('Never ends'),
                      selected: _repeatEnd == 'never',
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _repeatEnd = 'never'),
                    ),
                    ChoiceChip(
                      label: const Text('On a date'),
                      selected: _repeatEnd == 'date',
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _repeatEnd = 'date'),
                    ),
                    ChoiceChip(
                      label: const Text('After times'),
                      selected: _repeatEnd == 'count',
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _repeatEnd = 'count'),
                    ),
                  ],
                ),
                if (_repeatEnd == 'date') ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _isSaving ? null : _pickRepeatUntil,
                    icon: const Icon(Icons.event_outlined),
                    label: Text(
                      _repeatUntil == null
                          ? 'Choose end date'
                          : 'Until ${AppDates.display(_repeatUntil!)}',
                    ),
                  ),
                ],
                if (_repeatEnd == 'count') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _repeatCountController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'How many times in total?',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (_repeat == TaskRepeat.none || _repeatEnd != 'count') {
                        return null;
                      }
                      final count = int.tryParse((value ?? '').trim());
                      return (count == null || count < 1)
                          ? 'Enter 1 or more'
                          : null;
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  'Ticking this task done creates the next one. '
                  'Editing changes this one only.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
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
