import '../../../core/utils/app_dates.dart';
import '../../../shared/services/reminder_scheduler.dart';
import 'recurring.dart';

/// Decides WHAT the recurring reminder notifications say and WHEN.
///
/// Only FIXED-day rules (room rent on the 10th) get a phone reminder,
/// [RecurringRule.remindDaysBefore] days before the due date at 9 AM.
/// A flexible rule (salary, any day, amount varies) never gets one:
/// there is no honest date to remind on, so the dashboard and the
/// Recurring screen ask instead. The body names the rule and the due
/// date but never an amount, and notifications are private on the
/// lock screen (see LocalNotificationScheduler), so app-lock privacy
/// is respected.
///
/// Like the other reminder kinds this uses a fixed id range
/// (930000-930049; savings 910000-910029, tasks 920000-920099): every
/// sync cancels the whole range and schedules again, so confirming,
/// skipping, snoozing, pausing, deleting or restoring a backup can
/// never leave a stale reminder behind.
class RecurringReminderPlanner {
  RecurringReminderPlanner._();

  static const int baseId = 930000;
  static const int maxScheduled = 50;
  static const int reminderHour = 9;

  static const String channelId = 'recurring_reminders';
  static const String channelName = 'Recurring reminders';
  static const String channelDescription =
      'A reminder before a fixed monthly payment is due.';

  static List<int> get allIds => [
    for (var i = 0; i < maxScheduled; i++) baseId + i,
  ];

  /// The notifications to schedule as of [now]: every pending
  /// fixed-day month, plus NEXT month for each active fixed-day rule
  /// (its occurrence is only created when that month starts, but the
  /// rent reminder must still arrive even if the app was not opened
  /// in the new month yet). Past reminders are never scheduled; a
  /// snooze pushes the reminder to the snooze date.
  static List<ReminderRequest> plan({
    required RecurringOverview overview,
    required DateTime now,
  }) {
    final nextPeriod = RecurringMath.nextPeriod(overview.currentPeriod);
    final candidates = <RecurringItem>[
      ...overview.pending,
      for (final rule in overview.rules)
        if (rule.isActive && !rule.isFlexibleDay)
          RecurringItem(
            rule: rule,
            occurrence: RecurringOccurrence(
              // Synthetic: next month's row does not exist yet.
              id: -rule.id,
              ruleId: rule.id,
              period: nextPeriod,
              status: OccurrenceStatus.pending,
            ),
          ),
    ];
    final upcoming = <({RecurringItem item, DateTime at, String due})>[];
    for (final item in candidates) {
      if (!item.rule.isActive || !item.occurrence.isPending) continue;
      final due = RecurringMath.dueDate(item.rule, item.occurrence.period);
      if (due == null) continue; // flexible: no honest reminder date
      var remindOn = AppDates.addDays(due, -item.rule.remindDaysBefore);
      final snoozed = item.occurrence.snoozedUntil;
      if (snoozed != null && snoozed.compareTo(remindOn) > 0) {
        remindOn = snoozed;
      }
      final day = AppDates.fromDb(remindOn);
      final at = DateTime(day.year, day.month, day.day, reminderHour);
      if (!at.isAfter(now)) continue;
      upcoming.add((item: item, at: at, due: due));
    }
    upcoming.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0
          ? byTime
          : a.item.occurrence.id.compareTo(b.item.occurrence.id);
    });
    return [
      for (final (index, entry) in upcoming.take(maxScheduled).indexed)
        ReminderRequest(
          id: baseId + index,
          date: AppDates.toDb(entry.at),
          hour: reminderHour,
          minute: 0,
          title: 'Recurring reminder',
          body:
              '${entry.item.rule.title} is due '
              '${AppDates.display(AppDates.fromDb(entry.due))}. '
              'Open My Life OS to confirm it.',
          channelId: channelId,
          channelName: channelName,
          channelDescription: channelDescription,
        ),
    ];
  }
}
