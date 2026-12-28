import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/bill_reminder_service.dart';
import '../../data/bill_repository.dart';
import '../../domain/bill.dart';
import 'savings_reminder_provider.dart';

/// Gives screens the bill calendar repository.
final billRepositoryProvider = Provider<BillRepository>((ref) {
  return BillRepository(ref.watch(appDatabaseProvider));
});

/// All bills with all their payments. autoDispose: read fresh
/// every time the screen opens.
final billsOverviewProvider = FutureProvider.autoDispose<BillOverview>((ref) {
  return ref.watch(billRepositoryProvider).getOverview();
});

/// One bill with its payment history, by bill id.
final billDetailProvider = FutureProvider.autoDispose.family<BillDetail?, int>((
  ref,
  id,
) {
  return ref.watch(billRepositoryProvider).getDetail(id);
});

final billReminderServiceProvider = Provider<BillReminderService>((ref) {
  final repository = ref.watch(billRepositoryProvider);
  return BillReminderService(
    loadOverview: repository.getOverview,
    // The one shared notification system (also used by
    // savings/tasks/recurring/documents).
    scheduler: ref.watch(reminderSchedulerProvider),
  );
});

/// Call after ANY bill change: reload the calendar/detail and
/// re-plan the due-date reminder notifications. Reminder sync
/// runs in the background and NEVER throws: a notification
/// problem must not break saving a bill. After Mark paid or
/// deleting a payment, also call refreshAllFinanceData: the
/// expense changed balances and reports too.
void refreshBillsData(WidgetRef ref) {
  ref.invalidate(billsOverviewProvider);
  ref.invalidate(billDetailProvider);
  syncBillReminders(ref.read(billReminderServiceProvider));
}

void syncBillReminders(BillReminderService service) {
  service.sync().catchError((Object error) {
    debugPrint('Bill reminder sync failed: $error');
  });
}
