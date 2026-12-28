import '../../../shared/services/reminder_scheduler.dart';
import '../domain/document_reminder_plan.dart';
import '../domain/life_document.dart';

/// Keeps the phone's document expiry reminders in line with the
/// saved documents. Every sync cancels the whole document id
/// range and schedules again (see [DocumentReminderPlanner]),
/// so adding, editing, renewing, deleting or restoring a backup
/// can never leave a stale reminder behind. Savings, task and
/// recurring reminders use different id ranges and are never
/// touched here.
class DocumentReminderService {
  DocumentReminderService({
    required this._loadDocuments,
    required this._scheduler,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final Future<List<LifeDocument>> Function() _loadDocuments;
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
  /// Called when the person saves a document with an expiry date,
  /// never on app open, so nobody is asked out of nowhere.
  Future<ReminderPermission> requestPermission() async {
    await _scheduler.initialize();
    var permission = await _scheduler.permission();
    if (permission != ReminderPermission.granted) {
      permission = await _scheduler.requestPermission();
    }
    return permission;
  }

  /// Makes the phone match the documents. Safe to call as often
  /// as you like: it never creates duplicates. When notifications
  /// are not allowed, any old document reminders are cancelled
  /// and nothing is scheduled (the More badge still shows).
  Future<void> sync() => _serial(() async {
    if (await _scheduler.permission() != ReminderPermission.granted) {
      await _scheduler.cancel(DocumentReminderPlanner.allIds);
      return;
    }
    final documents = await _loadDocuments();
    final requests = DocumentReminderPlanner.plan(
      documents: documents,
      now: _now(),
    );
    await _scheduler.cancel(DocumentReminderPlanner.allIds);
    await _scheduler.schedule(requests);
  });
}
