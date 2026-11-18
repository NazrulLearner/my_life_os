import '../../../core/utils/app_dates.dart';
import '../../../shared/services/reminder_scheduler.dart';
import '../../settings/domain/savings_reminder_settings.dart';
import '../domain/savings_goal.dart';
import '../domain/savings_reminder_plan.dart';

/// What the settings and the saved reminders look like after a sync.
enum ReminderSyncResult {
  /// Reminders are switched off; nothing is scheduled.
  off,

  /// Switched on and the reminders were scheduled.
  scheduled,

  /// Switched on, but the phone does not allow notifications.
  permissionDenied,
}

/// Keeps the phone's scheduled notifications in line with the person's
/// settings and the current savings goals.
///
/// Two separate jobs: the settings are saved in SQLite; the notifications are
/// scheduled in the phone's operating system. This class connects them.
class SavingsReminderService {
  SavingsReminderService({
    required SavingsReminderSettingsStore settings,
    required Future<List<SavingsGoal>> Function() loadGoals,
    required ReminderScheduler scheduler,
    DateTime Function()? now,
  })  : _settings = settings,
        _loadGoals = loadGoals,
        _scheduler = scheduler,
        _now = now ?? DateTime.now;

  final SavingsReminderSettingsStore _settings;
  final Future<List<SavingsGoal>> Function() _loadGoals;
  final ReminderScheduler _scheduler;
  final DateTime Function() _now;

  // Runs one job at a time, so two quick changes can never overlap.
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<SavingsReminderSettings> loadSettings() =>
      _settings.getSavingsReminders();

  Future<ReminderPermission> permission() => _scheduler.permission();

  /// Makes the phone match the settings and the goals.
  /// Safe to call as often as you like: it never creates duplicates.
  Future<ReminderSyncResult> sync() => _serial(_sync);

  Future<ReminderSyncResult> _sync() async {
    final settings = await _settings.getSavingsReminders();
    if (!settings.enabled) {
      await _scheduler.cancel(SavingsReminderPlanner.allIds);
      return ReminderSyncResult.off;
    }

    if (await _scheduler.permission() != ReminderPermission.granted) {
      await _scheduler.cancel(SavingsReminderPlanner.allIds);
      return ReminderSyncResult.permissionDenied;
    }

    final goals = await _loadGoals();
    final now = _now();
    final requests = SavingsReminderPlanner.plan(
      goals: goals,
      today: AppDates.toDb(now),
      hour: settings.hour,
      minute: settings.minute,
      nowMinuteOfDay: now.hour * 60 + now.minute,
    );

    // Remove the old savings reminders first, then add the new ones.
    // (Only our own id range is touched, never other notifications.)
    await _scheduler.cancel(SavingsReminderPlanner.allIds);
    await _scheduler.schedule(requests);
    return ReminderSyncResult.scheduled;
  }

  /// Switches the reminders on or off.
  /// Turning ON asks the phone for permission first; if it is refused the
  /// setting stays OFF and [ReminderSyncResult.permissionDenied] is returned.
  Future<ReminderSyncResult> setEnabled(bool enabled) => _serial(() async {
        if (!enabled) {
          await _settings.saveSavingsRemindersEnabled(false);
          return _sync();
        }
        await _scheduler.initialize();
        var permission = await _scheduler.permission();
        if (permission != ReminderPermission.granted) {
          permission = await _scheduler.requestPermission();
        }
        if (permission != ReminderPermission.granted) {
          await _settings.saveSavingsRemindersEnabled(false);
          await _scheduler.cancel(SavingsReminderPlanner.allIds);
          return ReminderSyncResult.permissionDenied;
        }
        await _settings.saveSavingsRemindersEnabled(true);
        return _sync();
      });

  /// Saves a new time and re-plans the reminders (no duplicates).
  Future<ReminderSyncResult> setTime(int hour, int minute) =>
      _serial(() async {
        await _settings.saveSavingsReminderTime(hour, minute);
        return _sync();
      });
}
