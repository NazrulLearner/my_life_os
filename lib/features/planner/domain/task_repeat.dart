import '../../../core/utils/app_dates.dart';
import 'task.dart';

/// Pure repeat logic for Planner tasks.
///
/// Behaviour (documented for the owner):
/// - Completing a repeating occurrence creates ONE next occurrence.
/// - If completion is late, missed slots are skipped: the next
///   occurrence is the first slot after the completion day, never a
///   pile of past ones. Skipped slots still count toward an
///   "after N times" end, because those times have passed.
/// - Monthly/yearly repeats keep their anchor day: 31 Jan -> 28/29 Feb
///   -> 31 Mar; 29 Feb -> 28 Feb in plain years -> 29 Feb in leap years.
/// - End rules: never (both end fields null), on a date (next due date
///   must be on/before it), or after N occurrences in total.
class TaskRepeatPlan {
  TaskRepeatPlan._();

  /// The next due date ('YYYY-MM-DD') after [task] is completed on
  /// [completedOn] ('YYYY-MM-DD'), or null when the series ends.
  /// Also returns how many slots were stepped over (1 = the normal
  /// next slot; more when late completion skipped missed slots), so
  /// the occurrence number can advance by the same amount.
  static ({String dueDate, int steps})? nextAfterCompletion(
    PlannerTask task,
    String completedOn,
  ) {
    final due = task.dueDate;
    if (task.repeat == TaskRepeat.none || due == null) return null;

    var candidate = advance(due, task);
    var steps = 1;
    // Skip missed slots: next must be after the completion day.
    // (Completing early keeps the normal next slot, which is already
    // after today.) The loop is bounded by the end rules below and a
    // hard cap so a poisoned row can never spin forever.
    while (candidate.compareTo(completedOn) <= 0 && steps < 10000) {
      candidate = advance(candidate, task);
      steps++;
    }
    if (candidate.compareTo(completedOn) <= 0) return null;

    final until = task.repeatUntilDate;
    if (until != null && candidate.compareTo(until) > 0) return null;

    final maxCount = task.repeatMaxCount;
    if (maxCount != null && task.occurrenceNumber + steps > maxCount) {
      return null;
    }
    return (dueDate: candidate, steps: steps);
  }

  /// One repeat step forward from [dueDate] ('YYYY-MM-DD').
  static String advance(String dueDate, PlannerTask task) {
    final date = AppDates.fromDb(dueDate);
    final interval = task.repeatInterval < 1 ? 1 : task.repeatInterval;
    final anchorDay = task.repeatAnchorDay ?? date.day;
    final next = switch (task.repeat) {
      TaskRepeat.none => date,
      TaskRepeat.daily => DateTime(date.year, date.month, date.day + interval),
      TaskRepeat.weekly => DateTime(
        date.year,
        date.month,
        date.day + 7 * interval,
      ),
      TaskRepeat.monthly => _addMonths(date, interval, anchorDay),
      TaskRepeat.yearly => _addMonths(date, 12 * interval, anchorDay),
    };
    return AppDates.toDb(next);
  }

  static DateTime _addMonths(DateTime date, int months, int anchorDay) {
    final total = (date.year * 12 + (date.month - 1)) + months;
    final year = total ~/ 12;
    final month = total % 12 + 1;
    final lastDay = DateTime(year, month + 1, 0).day;
    final day = anchorDay > lastDay ? lastDay : anchorDay;
    return DateTime(year, month, day);
  }

  /// Short label for the list, e.g. 'Daily', 'Every 2 weeks',
  /// 'Monthly · until 31 Dec 2027', 'Weekly · 10 times'.
  /// Null when the task does not repeat.
  static String? label(PlannerTask task) {
    if (task.repeat == TaskRepeat.none) return null;
    final base = task.repeatInterval <= 1
        ? task.repeat.label
        : 'Every ${task.repeatInterval} ${task.repeat.unitPlural}';
    final until = task.repeatUntilDate;
    if (until != null) {
      return '$base · until ${AppDates.display(AppDates.fromDb(until))}';
    }
    final maxCount = task.repeatMaxCount;
    if (maxCount != null) return '$base · $maxCount times';
    return base;
  }
}
