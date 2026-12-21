import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/finance_refresh.dart';
import '../../../finance/presentation/providers/savings_reminder_provider.dart';
import '../../data/recurring_reminder_service.dart';
import '../../data/recurring_repository.dart';
import '../../domain/recurring.dart';

/// Gives screens the recurring repository.
final recurringRepositoryProvider = Provider<RecurringRepository>((ref) {
  return RecurringRepository(ref.watch(appDatabaseProvider));
});

/// Rules + pending months + this month's status. Reading it creates
/// this month's pending occurrence for each active rule (idempotent),
/// which is how the app "asks" on open. autoDispose: read fresh
/// every time a screen opens.
final recurringOverviewProvider = FutureProvider.autoDispose<RecurringOverview>(
  (ref) {
    return ref.watch(recurringRepositoryProvider).getOverview();
  },
);

final recurringReminderServiceProvider = Provider<RecurringReminderService>((
  ref,
) {
  final repository = ref.watch(recurringRepositoryProvider);
  return RecurringReminderService(
    loadOverview: repository.getOverview,
    // The one shared notification system (also used by savings/tasks).
    scheduler: ref.watch(reminderSchedulerProvider),
  );
});

/// Call after ANY recurring change. Confirming posts a transaction,
/// so finance balances/reports/dashboard can all change too, and the
/// fixed-day reminder notifications are re-planned. Reminder sync
/// runs in the background and NEVER throws: a notification problem
/// must not break confirming rent.
void refreshRecurringData(WidgetRef ref) {
  ref.invalidate(recurringOverviewProvider);
  refreshAllFinanceData(ref);
  syncRecurringReminders(ref.read(recurringReminderServiceProvider));
}

void syncRecurringReminders(RecurringReminderService service) {
  service.sync().catchError((Object error) {
    debugPrint('Recurring reminder sync failed: $error');
  });
}
