import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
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
      helpText: context.tr('Choose the due date', 'শেষ তারিখ বেছে নিন'),
    );
    if (picked != null) setState(() => _dueDate = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _dueTime ?? TimeOfDay.now(),
      helpText: context.tr('Choose the due time', 'শেষ সময় বেছে নিন'),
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
      helpText: context.tr(
        'Repeat until this date',
        'এই তারিখ পর্যন্ত পুনরাবৃত্তি',
      ),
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
          SnackBar(
            content: Text(
              context.tr(
                'Task saved, but notifications are off for this app, so '
                    'the reminder cannot appear. Allow notifications in the '
                    'phone settings to use reminders.',
                'কাজ সংরক্ষিত হয়েছে, কিন্তু এই অ্যাপের নোটিফিকেশন বন্ধ '
                    'আছে, তাই রিমাইন্ডার আসতে পারবে না। রিমাইন্ডার '
                    'ব্যবহার করতে ফোনের সেটিংসে নোটিফিকেশন অনুমতি দিন।',
              ),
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
    setState(() => _isSaving = true);
    try {
      await ref.read(taskRepositoryProvider).delete(task.id);
      refreshTasks(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Task deleted', 'কাজ মুছে ফেলা হয়েছে')),
        ),
      );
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
        title: Text(
          _isEditing
              ? context.tr('Edit task', 'কাজ সম্পাদনা')
              : context.tr('Add task', 'কাজ যোগ করুন'),
        ),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete task', 'কাজ মুছে ফেলুন'),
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
                decoration: InputDecoration(
                  labelText: context.tr(
                    'What needs to be done?',
                    'কী করতে হবে?',
                  ),
                  hintText: context.tr(
                    'For example: Call the exchange house',
                    'যেমন: এক্সচেঞ্জ হাউসে কল করুন',
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? context.tr(
                        'Enter what needs to be done',
                        'কী করতে হবে তা লিখুন',
                      )
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _noteController,
                enabled: !_isSaving,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Due date (optional)', 'শেষ তারিখ (ঐচ্ছিক)'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickDate,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        _dueDate == null
                            ? context.tr('No date', 'তারিখ নেই')
                            : AppDates.display(_dueDate!),
                      ),
                    ),
                  ),
                  if (_dueDate != null)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: context.tr('Clear date', 'তারিখ মুছুন'),
                      onPressed: _isSaving ? null : _clearDate,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Due time (optional)', 'শেষ সময় (ঐচ্ছিক)'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSaving ? null : _pickTime,
                      icon: const Icon(Icons.schedule_outlined),
                      label: Text(
                        _dueTime == null
                            ? context.tr('No time', 'সময় নেই')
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
                      tooltip: context.tr('Clear time', 'সময় মুছুন'),
                      onPressed: _isSaving ? null : _clearTime,
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Priority', 'অগ্রাধিকার'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final priority in TaskPriority.values)
                    ChoiceChip(
                      label: Text(_priorityLabel(context, priority)),
                      selected: _priority == priority,
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _priority = priority),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Reminder', 'রিমাইন্ডার'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (!_canRemind)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    context.tr(
                      'Choose a due date and a due time first, then a '
                          'reminder can be set.',
                      'আগে শেষ তারিখ ও শেষ সময় বেছে নিন, তারপর '
                          'রিমাইন্ডার দেওয়া যাবে।',
                    ),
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
                    label: Text(context.tr('No reminder', 'রিমাইন্ডার নেই')),
                    selected: _reminderMinutesBefore == null && !_reminderDaily,
                    onSelected: _isSaving
                        ? null
                        : (_) => setState(() {
                            _reminderMinutesBefore = null;
                            _reminderDaily = false;
                          }),
                  ),
                  ChoiceChip(
                    label: Text(
                      context.tr(
                        'Every day until done',
                        'শেষ না হওয়া পর্যন্ত প্রতিদিন',
                      ),
                    ),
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
                      label: Text(_reminderLabel(context, minutes)),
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
              Text(
                context.tr('Repeat', 'পুনরাবৃত্তি'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (_dueDate == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    context.tr(
                      'Choose a due date first: that is the first day '
                          'the task happens, then it can repeat.',
                      'আগে শেষ তারিখ বেছে নিন: সেটিই কাজটির প্রথম '
                          'দিন, তারপর এটি পুনরাবৃত্তি হতে পারবে।',
                    ),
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
                      label: Text(_repeatLabel(context, repeat)),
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
                    Text(context.tr('Every', 'প্রতি')),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline),
                      tooltip: context.tr('Less often', 'কম ঘন ঘন'),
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
                      tooltip: context.tr('More often', 'বেশি ঘন ঘন'),
                      onPressed: _isSaving || _repeatInterval >= 365
                          ? null
                          : () => setState(() => _repeatInterval++),
                    ),
                    Text(
                      context.tr(
                        _repeatInterval == 1
                            ? _repeat.unitPlural.substring(
                                0,
                                _repeat.unitPlural.length - 1,
                              )
                            : _repeat.unitPlural,
                        _repeatUnitLabel(_repeat),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr('Ends', 'শেষ হবে'),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ChoiceChip(
                      label: Text(context.tr('Never ends', 'কখনো শেষ হবে না')),
                      selected: _repeatEnd == 'never',
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _repeatEnd = 'never'),
                    ),
                    ChoiceChip(
                      label: Text(context.tr('On a date', 'একটি তারিখে')),
                      selected: _repeatEnd == 'date',
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _repeatEnd = 'date'),
                    ),
                    ChoiceChip(
                      label: Text(context.tr('After times', 'কয়েকবারের পর')),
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
                          ? context.tr(
                              'Choose end date',
                              'শেষের তারিখ বেছে নিন',
                            )
                          : context.tr(
                              'Until ${AppDates.display(_repeatUntil!)}',
                              '${AppDates.display(_repeatUntil!)} পর্যন্ত',
                            ),
                    ),
                  ),
                ],
                if (_repeatEnd == 'count') ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: _repeatCountController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'How many times in total?',
                        'মোট কতবার?',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) {
                      if (_repeat == TaskRepeat.none || _repeatEnd != 'count') {
                        return null;
                      }
                      final count = int.tryParse((value ?? '').trim());
                      return (count == null || count < 1)
                          ? context.tr('Enter 1 or more', '1 বা তার বেশি লিখুন')
                          : null;
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'Ticking this task done creates the next one. '
                        'Editing changes this one only.',
                    'এই কাজটি সম্পন্ন হিসেবে টিক দিলে পরেরটি তৈরি '
                        'হবে। সম্পাদনা করলে শুধু এটিই বদলাবে।',
                  ),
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
                    : Text(
                        _isEditing
                            ? context.tr(
                                'Save changes',
                                'পরিবর্তন সংরক্ষণ করুন',
                              )
                            : context.tr('Save task', 'কাজ সংরক্ষণ করুন'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Domain labels (English in the enum) in the chosen language.
String _priorityLabel(BuildContext context, TaskPriority priority) =>
    switch (priority) {
      TaskPriority.low => context.tr('Low', 'কম'),
      TaskPriority.normal => context.tr('Normal', 'সাধারণ'),
      TaskPriority.high => context.tr('High', 'উচ্চ'),
    };

String _repeatLabel(BuildContext context, TaskRepeat repeat) =>
    switch (repeat) {
      TaskRepeat.none => context.tr('No repeat', 'পুনরাবৃত্তি নেই'),
      TaskRepeat.daily => context.tr('Daily', 'প্রতিদিন'),
      TaskRepeat.weekly => context.tr('Weekly', 'সাপ্তাহিক'),
      TaskRepeat.monthly => context.tr('Monthly', 'মাসিক'),
      TaskRepeat.yearly => context.tr('Yearly', 'বার্ষিক'),
    };

/// Bangla unit for "প্রতি N …" (same word for 1 and many).
String _repeatUnitLabel(TaskRepeat repeat) => switch (repeat) {
  TaskRepeat.daily => 'দিনে',
  TaskRepeat.weekly => 'সপ্তাহে',
  TaskRepeat.monthly => 'মাসে',
  TaskRepeat.yearly => 'বছরে',
  TaskRepeat.none => '',
};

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
