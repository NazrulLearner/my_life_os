import '../../../core/utils/app_dates.dart';
import '../../../shared/services/reminder_scheduler.dart';
import 'task.dart';

/// The sections of the Planner list, in display order.
enum TaskGroup {
  overdue('Overdue'),
  today('Today'),
  upcoming('Upcoming'),
  noDate('No date'),
  done('Done');

  const TaskGroup(this.label);

  final String label;
}

/// Pure Planner logic: grouping, sorting, labels and reminder planning.
///
/// No Flutter or database code, so it can be tested with plain unit
/// tests. "Today" is always passed in as 'YYYY-MM-DD' (the phone's date).
class TaskPlan {
  TaskPlan._();

  /// Which section [task] belongs to on [today] ('YYYY-MM-DD').
  ///
  /// Overdue is by DATE: a task due today stays in Today even after its
  /// time has passed, so the day's list does not change under you.
  static TaskGroup groupOf(PlannerTask task, String today) {
    if (task.isDone) return TaskGroup.done;
    final due = task.dueDate;
    if (due == null) return TaskGroup.noDate;
    final compare = due.compareTo(today);
    if (compare < 0) return TaskGroup.overdue;
    if (compare == 0) return TaskGroup.today;
    return TaskGroup.upcoming;
  }

  /// Tasks split into sections (empty sections omitted), each sorted so
  /// the most urgent work is first.
  static Map<TaskGroup, List<PlannerTask>> grouped(
    List<PlannerTask> tasks,
    String today,
  ) {
    final result = <TaskGroup, List<PlannerTask>>{};
    for (final group in TaskGroup.values) {
      final inGroup = tasks.where((t) => groupOf(t, today) == group).toList()
        ..sort((a, b) => _compare(a, b, group));
      if (inGroup.isNotEmpty) result[group] = inGroup;
    }
    return result;
  }

  static int _compare(PlannerTask a, PlannerTask b, TaskGroup group) {
    if (group == TaskGroup.done) {
      // Most recently finished first.
      final byDone = (b.completedAt ?? '').compareTo(a.completedAt ?? '');
      if (byDone != 0) return byDone;
      return b.id.compareTo(a.id);
    }
    // Earlier due date first (no-date tasks all compare equal here).
    final byDate = (a.dueDate ?? '').compareTo(b.dueDate ?? '');
    if (byDate != 0) return byDate;
    // Then earlier time first; tasks without a time go last that day.
    final byTime = (a.dueTime ?? '99:99').compareTo(b.dueTime ?? '99:99');
    if (byTime != 0) return byTime;
    // Then higher priority first, then oldest first (stable, fair).
    final byPriority = b.priority.rank.compareTo(a.priority.rank);
    if (byPriority != 0) return byPriority;
    return a.id.compareTo(b.id);
  }

  /// Open tasks that need attention today: overdue + due today, in the
  /// same order as the Planner list. Used by the home dashboard.
  static List<PlannerTask> attentionToday(
    List<PlannerTask> tasks,
    String today,
  ) {
    final groups = grouped(tasks, today);
    return [...?groups[TaskGroup.overdue], ...?groups[TaskGroup.today]];
  }

  /// 'Today', 'Tomorrow', 'Yesterday', or '25 Dec' (with the year when it
  /// is not this year), plus the time when the task has one:
  /// 'Today · 5:00 AM'. Null when the task has no date.
  static String? dueLabel(PlannerTask task, String today) {
    final due = task.dueDate;
    if (due == null) return null;
    final days = AppDates.daysBetween(today, due);
    final String dayLabel;
    if (days == 0) {
      dayLabel = 'Today';
    } else if (days == 1) {
      dayLabel = 'Tomorrow';
    } else if (days == -1) {
      dayLabel = 'Yesterday';
    } else {
      final date = AppDates.fromDb(due);
      final sameYear = date.year == AppDates.fromDb(today).year;
      final full = AppDates.display(date); // '25 Dec 2026'
      dayLabel = sameYear ? full.substring(0, full.length - 5) : full;
    }
    final time = task.dueTime;
    if (time == null) return dayLabel;
    return '$dayLabel · ${timeLabel(time)}';
  }

  /// '17:05' -> '5:05 PM', '05:00' -> '5:00 AM', '00:30' -> '12:30 AM'.
  static String timeLabel(String hhMm) {
    final hour = int.parse(hhMm.substring(0, 2));
    final minute = hhMm.substring(3, 5);
    final suffix = hour < 12 ? 'AM' : 'PM';
    var hour12 = hour % 12;
    if (hour12 == 0) hour12 = 12;
    return '$hour12:$minute $suffix';
  }

  /// 'HH:MM' for an hour/minute pair, e.g. (5, 0) -> '05:00'.
  static String timeCode(int hour, int minute) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(hour)}:${two(minute)}';
  }

  /// The exact moment a reminder should appear, or null when the task
  /// cannot have one (done, no reminder chosen, or no due date/time).
  static DateTime? reminderAt(PlannerTask task) {
    final offset = task.reminderMinutesBefore;
    final dueDate = task.dueDate;
    final dueTime = task.dueTime;
    if (task.isDone || offset == null || dueDate == null || dueTime == null) {
      return null;
    }
    final day = AppDates.fromDb(dueDate);
    final due = DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(dueTime.substring(0, 2)),
      int.parse(dueTime.substring(3, 5)),
    );
    return due.subtract(Duration(minutes: offset));
  }
}

/// Decides WHAT the task reminder notifications say and WHEN they appear.
///
/// Like the savings reminders, this uses a fixed range of notification
/// ids: every sync cancels the whole range and schedules the nearest
/// [maxScheduled] future reminders again. That way edits, deletes,
/// done-toggles and backup restores can never leave a stale reminder
/// behind, and ids can never collide with savings reminders
/// (910000-910029).
class TaskReminderPlanner {
  TaskReminderPlanner._();

  static const int baseId = 920000;
  static const int maxScheduled = 100;

  static const String channelId = 'task_reminders';
  static const String channelName = 'Task reminders';
  static const String channelDescription = 'A reminder before a task is due.';

  static List<int> get allIds => [
    for (var i = 0; i < maxScheduled; i++) baseId + i,
  ];

  /// How many future days of "every day until done" reminders are
  /// scheduled at once. Every app open / task change re-plans, so the
  /// window keeps rolling forward; 14 days covers a phone left alone.
  static const int dailyReminderDays = 14;

  /// The next [dailyReminderDays] reminder moments for an
  /// every-day-until-done task: at the due time, starting on the due
  /// date (never before it), skipping moments already past. Empty
  /// when the task is done or has no due date/time.
  static List<DateTime> dailyReminderAts(PlannerTask task, DateTime now) {
    final dueDate = task.dueDate;
    final dueTime = task.dueTime;
    if (task.isDone ||
        !task.reminderDaily ||
        dueDate == null ||
        dueTime == null) {
      return const [];
    }
    final hour = int.parse(dueTime.substring(0, 2));
    final minute = int.parse(dueTime.substring(3, 5));
    final dueDay = AppDates.fromDb(dueDate);
    var day = DateTime(dueDay.year, dueDay.month, dueDay.day);
    final today = DateTime(now.year, now.month, now.day);
    if (day.isBefore(today)) day = today;
    final result = <DateTime>[];
    while (result.length < dailyReminderDays) {
      final at = DateTime(day.year, day.month, day.day, hour, minute);
      if (at.isAfter(now)) result.add(at);
      day = DateTime(day.year, day.month, day.day + 1);
    }
    return result;
  }

  /// The notifications to schedule for [tasks] as of [now]. Past
  /// reminders are never scheduled.
  static List<ReminderRequest> plan({
    required List<PlannerTask> tasks,
    required DateTime now,
  }) {
    final upcoming = <({PlannerTask task, DateTime at})>[];
    for (final task in tasks) {
      if (task.reminderDaily) {
        for (final at in dailyReminderAts(task, now)) {
          upcoming.add((task: task, at: at));
        }
        continue;
      }
      final at = TaskPlan.reminderAt(task);
      if (at == null || !at.isAfter(now)) continue;
      upcoming.add((task: task, at: at));
    }
    upcoming.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.task.id.compareTo(b.task.id);
    });

    final today = AppDates.toDb(now);
    return [
      for (final (index, entry) in upcoming.take(maxScheduled).indexed)
        ReminderRequest(
          id: baseId + index,
          date: AppDates.toDb(entry.at),
          hour: entry.at.hour,
          minute: entry.at.minute,
          title: 'Task reminder',
          body: _body(entry.task, today),
          channelId: channelId,
          channelName: channelName,
          channelDescription: channelDescription,
        ),
    ];
  }

  static String _body(PlannerTask task, String today) {
    final due = TaskPlan.dueLabel(task, today);
    if (due == null) return task.title;
    return '${task.title}\nDue: $due';
  }
}
