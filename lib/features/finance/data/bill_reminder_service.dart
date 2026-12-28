import '../../../shared/services/reminder_scheduler.dart';
import '../domain/bill.dart';
import '../domain/bill_reminder_plan.dart';

/// Keeps the phone's bill due reminders in line with the saved
/// bills. Every sync cancels the whole bill id range and
/// schedules again (see [BillReminderPlanner]), so adding,
/// editing, marking paid, deactivating, deleting or restoring a
/// backup can never leave a stale reminder behind. Savings,
/// task, recurring and document reminders use different id
/// ranges and are never touched here.
class BillReminderService {
  BillReminderService({
    required this._loadOverview,
    required this._scheduler,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<BillOverview> Function() _loadOverview;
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
  /// Called when the person saves an active bill, never on app
  /// open, so nobody is asked out of nowhere.
  Future<ReminderPermission> requestPermission() async {
    await _scheduler.initialize();
    var permission = await _scheduler.permission();
    if (permission != ReminderPermission.granted) {
      permission = await _scheduler.requestPermission();
    }
    return permission;
  }

  /// Makes the phone match the bills. Safe to call as often as
  /// you like: it never creates duplicates. When notifications
  /// are not allowed, any old bill reminders are cancelled and
  /// nothing is scheduled (the in-app overdue summary still
  /// shows).
  Future<void> sync() => _serial(() async {
    if (await _scheduler.permission() != ReminderPermission.granted) {
      await _scheduler.cancel(BillReminderPlanner.allIds);
      return;
    }
    final overview = await _loadOverview();
    final requests = BillReminderPlanner.plan(overview: overview, now: _now());
    await _scheduler.cancel(BillReminderPlanner.allIds);
    await _scheduler.schedule(requests);
  });
}
