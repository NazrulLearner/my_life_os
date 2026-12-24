/// How important a task is. Fixed list, like transaction types:
/// the database only allows these exact codes.
enum TaskPriority {
  low('low', 'Low'),
  normal('normal', 'Normal'),
  high('high', 'High');

  const TaskPriority(this.code, this.label);

  final String code;
  final String label;

  /// Higher sorts first.
  int get rank => switch (this) {
    TaskPriority.high => 2,
    TaskPriority.normal => 1,
    TaskPriority.low => 0,
  };

  static TaskPriority fromCode(String code) {
    return TaskPriority.values.firstWhere(
      (priority) => priority.code == code,
      orElse: () => TaskPriority.normal,
    );
  }
}

/// How a task repeats. Fixed list; the database only allows these codes.
enum TaskRepeat {
  none('none', 'No repeat', ''),
  daily('daily', 'Daily', 'days'),
  weekly('weekly', 'Weekly', 'weeks'),
  monthly('monthly', 'Monthly', 'months'),
  yearly('yearly', 'Yearly', 'years');

  const TaskRepeat(this.code, this.label, this.unitPlural);

  final String code;
  final String label;
  final String unitPlural;

  static TaskRepeat fromCode(String? code) {
    return TaskRepeat.values.firstWhere(
      (repeat) => repeat.code == code,
      orElse: () => TaskRepeat.none,
    );
  }
}

/// One task in the Planner: a thing to do, for today or another day.
///
/// The due date is text 'YYYY-MM-DD' and the due time is text 'HH:MM'
/// (24-hour), both in the phone's local time, like every other date in
/// the app. A task may have no date at all ("someday"); a reminder needs
/// both a date and a time, so we know the exact moment to remind.
class PlannerTask {
  const PlannerTask({
    required this.id,
    required this.title,
    required this.priority,
    required this.isDone,
    this.note,
    this.dueDate,
    this.dueTime,
    this.reminderMinutesBefore,
    this.completedAt,
    this.reminderDaily = false,
    this.repeat = TaskRepeat.none,
    this.repeatInterval = 1,
    this.repeatUntilDate,
    this.repeatMaxCount,
    this.repeatAnchorDay,
    this.seriesId,
    this.occurrenceNumber = 1,
  });

  final int id;
  final String title;
  final String? note;

  /// 'YYYY-MM-DD', or null for a task with no date.
  final String? dueDate;

  /// 'HH:MM' (24-hour), or null when no time was chosen.
  final String? dueTime;

  final TaskPriority priority;
  final bool isDone;

  /// How many minutes before the due moment to remind, or null for no
  /// reminder. One of 0, 15, 60, 1440 (see [TaskReminderOptions]).
  final int? reminderMinutesBefore;

  /// ISO-8601 moment the task was finished, or null while it is open.
  final String? completedAt;

  /// "Every day until done": remind at the due time every day from the
  /// due date until the task is completed. Mutually exclusive with
  /// [reminderMinutesBefore] in the form.
  final bool reminderDaily;

  final TaskRepeat repeat;

  /// Every N days/weeks/months/years (1 = every one).
  final int repeatInterval;

  /// Repeat end: last allowed due date ('YYYY-MM-DD'), or null.
  final String? repeatUntilDate;

  /// Repeat end: total occurrences allowed, or null. Both end fields
  /// null means the series never ends (e.g. Somity work).
  final int? repeatMaxCount;

  /// Original day-of-month for monthly/yearly repeats, so a clamped
  /// 31 Jan -> 28 Feb returns to 31 Mar.
  final int? repeatAnchorDay;

  /// Id of the first occurrence of this series (its own id for the
  /// first), or null for a task that does not repeat.
  final int? seriesId;

  /// 1 for the first occurrence, 2 for the next, and so on.
  final int occurrenceNumber;

  bool get isOpen => !isDone;
}

/// The reminder choices offered in the task form, in minutes before the
/// due moment. The database only allows these values (or null).
class TaskReminderOptions {
  TaskReminderOptions._();

  static const List<int> minutes = [0, 15, 60, 1440];

  static String label(int? minutesBefore) {
    return switch (minutesBefore) {
      null => 'No reminder',
      0 => 'At the time',
      15 => '15 min before',
      60 => '1 hour before',
      1440 => '1 day before',
      _ => '$minutesBefore min before',
    };
  }
}
