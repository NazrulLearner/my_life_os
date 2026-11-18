import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../../shared/services/local_notification_scheduler.dart';
import '../../../../shared/services/reminder_scheduler.dart';
import '../../../settings/presentation/providers/settings_provider.dart';
import '../../data/savings_reminder_service.dart';
import '../../data/savings_repository.dart';

/// The phone's notification system. One shared instance for the whole app.
final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) {
  return LocalNotificationScheduler();
});

final savingsReminderServiceProvider = Provider<SavingsReminderService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return SavingsReminderService(
    settings: ref.watch(settingsRepositoryProvider),
    loadGoals: () => SavingsRepository(database).getGoals(),
    scheduler: ref.watch(reminderSchedulerProvider),
  );
});

/// Does the phone currently allow notifications?
final notificationPermissionProvider =
    FutureProvider.autoDispose<ReminderPermission>((ref) {
  return ref.watch(savingsReminderServiceProvider).permission();
});

/// Re-plans the phone's reminders (e.g. after a goal changed or the app
/// opened). Runs in the background and NEVER throws: a notification problem
/// must not break saving a goal.
void syncSavingsReminders(SavingsReminderService service) {
  service.sync().catchError((Object error) {
    debugPrint('Savings reminder sync failed: $error');
    return ReminderSyncResult.off;
  });
}
