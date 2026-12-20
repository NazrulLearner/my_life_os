/// One notification to show at an exact date and time.
class ReminderRequest {
  const ReminderRequest({
    required this.id,
    required this.date,
    required this.hour,
    required this.minute,
    required this.title,
    required this.body,
    this.channelId,
    this.channelName,
    this.channelDescription,
  });

  /// Notification id. The same id always REPLACES an earlier notification,
  /// which is how we avoid duplicates.
  final int id;

  /// 'YYYY-MM-DD' in the phone's local time.
  final String date;
  final int hour;
  final int minute;
  final String title;
  final String body;

  /// Android notification channel. Null uses the scheduler's default
  /// channel (savings reminders); task reminders pass their own so the
  /// phone's notification settings can tell them apart.
  final String? channelId;
  final String? channelName;
  final String? channelDescription;
}

enum ReminderPermission { granted, denied }

/// The only thing the rest of the app knows about phone notifications.
/// The real implementation (local_notification_scheduler.dart) talks to the
/// operating system. Tests use a fake one.
abstract class ReminderScheduler {
  /// Prepares notifications. Safe to call many times.
  Future<void> initialize();

  /// Are notifications allowed right now?
  Future<ReminderPermission> permission();

  /// Asks the person to allow notifications (shows the system question).
  Future<ReminderPermission> requestPermission();

  /// Cancels the notifications with these ids (and no others).
  Future<void> cancel(Iterable<int> ids);

  /// Schedules every request. A request with an id that is already
  /// scheduled replaces it.
  Future<void> schedule(List<ReminderRequest> requests);
}
