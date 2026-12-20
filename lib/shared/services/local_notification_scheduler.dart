import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../core/utils/app_dates.dart';
import 'reminder_scheduler.dart';

/// The real notification scheduler for Android.
///
/// This is the ONLY file that talks to the notification plugin, the timezone
/// database and the phone's timezone. Everything else uses [ReminderScheduler].
///
/// Reminders use "inexact" alarms: Android may show them a few minutes late
/// to save battery, but the app needs no special "exact alarm" permission.
class LocalNotificationScheduler implements ReminderScheduler {
  LocalNotificationScheduler();

  static const String _channelId = 'savings_reminders';
  static const String _channelName = 'Savings reminders';
  static const String _channelDescription =
      'A daily reminder of how much to save for your goals.';

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  Future<void>? _initializing;

  @override
  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    tz_data.initializeTimeZones();
    tz.setLocalLocation(await _findLocalLocation());

    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
  }

  /// The phone's timezone, e.g. "Asia/Qatar".
  /// If the name cannot be read, falls back to any timezone with the same
  /// current offset from UTC, then to UTC.
  Future<tz.Location> _findLocalLocation() async {
    try {
      final dynamic info = await FlutterTimezone.getLocalTimezone();
      // Older versions of the package return a String, newer ones an object.
      final String name = info is String ? info : (info.identifier as String);
      return tz.getLocation(name);
    } catch (_) {
      final phoneOffsetMs = DateTime.now().timeZoneOffset.inMilliseconds;
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final location in tz.timeZoneDatabase.locations.values) {
        // Newer timezone versions give a Duration, older ones an int (ms).
        final dynamic offset = location.timeZone(now).offset;
        final offsetMs = offset is Duration
            ? offset.inMilliseconds
            : offset as int;
        if (offsetMs == phoneOffsetMs) return location;
      }
      return tz.UTC;
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<ReminderPermission> permission() async {
    await initialize();
    final enabled = await _android?.areNotificationsEnabled();
    return enabled == true
        ? ReminderPermission.granted
        : ReminderPermission.denied;
  }

  @override
  Future<ReminderPermission> requestPermission() async {
    await initialize();
    final granted = await _android?.requestNotificationsPermission();
    return granted == true
        ? ReminderPermission.granted
        : ReminderPermission.denied;
  }

  @override
  Future<void> cancel(Iterable<int> ids) async {
    await initialize();
    for (final id in ids) {
      await _plugin.cancel(id: id);
    }
  }

  @override
  Future<void> schedule(List<ReminderRequest> requests) async {
    await initialize();
    final now = tz.TZDateTime.now(tz.local);

    for (final request in requests) {
      final day = AppDates.fromDb(request.date);
      final when = tz.TZDateTime(
        tz.local,
        day.year,
        day.month,
        day.day,
        request.hour,
        request.minute,
      );
      if (!when.isAfter(now)) continue; // never schedule into the past

      await _plugin.zonedSchedule(
        id: request.id,
        title: request.title,
        body: request.body,
        scheduledDate: when,
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            request.channelId ?? _channelId,
            request.channelName ?? _channelName,
            channelDescription:
                request.channelDescription ?? _channelDescription,
            importance: Importance.defaultImportance,
            // Amounts and task titles stay off the lock screen.
            visibility: NotificationVisibility.private,
            priority: Priority.defaultPriority,
            styleInformation: BigTextStyleInformation(request.body),
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
