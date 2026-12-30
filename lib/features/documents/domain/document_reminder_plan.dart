import '../../../core/utils/app_dates.dart';
import '../../../shared/services/reminder_scheduler.dart';
import 'life_document.dart';

/// Decides WHAT the document expiry notifications say and WHEN.
///
/// One reminder per document with an expiry date, at 9 AM on
/// (expiry - remind_days_before). When that day has already
/// passed but the document has not expired yet (e.g. a QID added
/// 20 days before expiry with the default 30-day reminder), the
/// reminder is planned for the next 9 AM instead of never: each
/// app-open sync re-plans it, so inside the reminder window it
/// repeats daily until the document is renewed, edited or
/// deleted. Expired documents get no notification (the in-app
/// badge and list keep showing them); nothing is ever scheduled
/// after the expiry date.
///
/// The body names the document, holder and expiry date but NEVER
/// the document number, and notifications are private on the
/// lock screen (see LocalNotificationScheduler).
///
/// Like the other reminder kinds this uses a fixed id range
/// (940000-940049; savings 910000+, tasks 920000+, recurring
/// 930000+): every sync cancels the whole range and schedules
/// again, so adding, editing, renewing, deleting or restoring a
/// backup can never leave a stale reminder behind.
class DocumentReminderPlanner {
  DocumentReminderPlanner._();

  static const int baseId = 940000;
  static const int maxScheduled = 50;
  static const int reminderHour = 9;

  static const String channelId = 'document_reminders';
  static const String channelName = 'Document expiry reminders';
  static const String channelDescription =
      'A reminder before a document (QID, passport, ...) expires.';

  static List<int> get allIds => [
    for (var i = 0; i < maxScheduled; i++) baseId + i,
  ];

  /// The notifications to schedule as of [now], soonest first.
  static List<ReminderRequest> plan({
    required List<LifeDocument> documents,
    required DateTime now,
  }) {
    final today = AppDates.toDb(now);
    final upcoming = <({LifeDocument document, DateTime at})>[];
    for (final document in documents) {
      final expiry = document.expiryOn;
      if (expiry == null) continue; // no expiry: nothing to remind
      if (expiry.compareTo(today) < 0) continue; // already expired
      var remindOn = AppDates.addDays(expiry, -document.remindDaysBefore);
      var day = AppDates.fromDb(remindOn);
      var at = DateTime(day.year, day.month, day.day, reminderHour);
      if (!at.isAfter(now)) {
        // The reminder day already passed but expiry has not:
        // remind at the next 9 AM (today if still ahead, else
        // tomorrow), never after the expiry date.
        final next = now.hour < reminderHour
            ? DateTime(now.year, now.month, now.day, reminderHour)
            : DateTime(now.year, now.month, now.day + 1, reminderHour);
        remindOn = AppDates.toDb(next);
        if (remindOn.compareTo(expiry) > 0) continue;
        day = AppDates.fromDb(remindOn);
        at = DateTime(day.year, day.month, day.day, reminderHour);
        if (!at.isAfter(now)) continue;
      }
      upcoming.add((document: document, at: at));
    }
    upcoming.sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime != 0 ? byTime : a.document.id.compareTo(b.document.id);
    });
    return [
      for (final (index, entry) in upcoming.take(maxScheduled).indexed)
        ReminderRequest(
          id: baseId + index,
          date: AppDates.toDb(entry.at),
          hour: reminderHour,
          minute: 0,
          title: 'Document expiry reminder',
          body:
              '${entry.document.title} (${entry.document.holderName}) '
              'expires '
              '${AppDates.display(AppDates.fromDb(entry.document.expiryOn!))}. '
              'Open My Life OS to renew it.',
          channelId: channelId,
          channelName: channelName,
          channelDescription: channelDescription,
        ),
    ];
  }
}
