import '../../../shared/services/reminder_scheduler.dart';
import '../domain/task.dart';
import '../domain/task_plan.dart';

/// Keeps the phone's task reminder notifications in line with the tasks.
///
/// Every sync cancels the whole task-reminder id range and schedules the
/// nearest future reminders again (see [TaskReminderPlanner]), so an
/// edit, a done-toggle, a delete or a backup restore can never leave a
/// stale reminder behind. Savings reminders use a different id range
/// and are never touched here.
class TaskReminderService {
  TaskReminderService({
    required this._loadTasks,
    required this._scheduler,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<List<PlannerTask>> Function() _loadTasks;
  final ReminderScheduler _scheduler;
  final DateTime Function() _now;

  // Runs one job at a time, so two quick changes can never overlap.
  Future<void> _tail = Future<void>.value();

  Future<T> _serial<T>(Future<T> Function() job) {
    final result = _tail.then((_) => job());
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<ReminderPermission> permission() => _scheduler.permission();

  /// Asks the phone for notification permission (system question).
  /// Called when the person saves a task WITH a reminder, never on
  /// app open, so nobody is asked out of nowhere.
  Future<ReminderPermission> requestPermission() async {
    await _scheduler.initialize();
    var permission = await _scheduler.permission();
    if (permission != ReminderPermission.granted) {
      permission = await _scheduler.requestPermission();
    }
    return permission;
  }

  /// Makes the phone match the tasks. Safe to call as often as you
  /// like: it never creates duplicates. When notifications are not
  /// allowed, any old task reminders are cancelled and nothing is
  /// scheduled (the tasks themselves are untouched).
  Future<void> sync() => _serial(() async {
    if (await _scheduler.permission() != ReminderPermission.granted) {
      await _scheduler.cancel(TaskReminderPlanner.allIds);
      return;
    }
    final tasks = await _loadTasks();
    final requests = TaskReminderPlanner.plan(tasks: tasks, now: _now());
    await _scheduler.cancel(TaskReminderPlanner.allIds);
    await _scheduler.schedule(requests);
  });
}
