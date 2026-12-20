import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/savings_reminder_provider.dart';
import '../../data/task_reminder_service.dart';
import '../../data/task_repository.dart';
import '../../domain/task.dart';

/// Gives screens the task repository.
final taskRepositoryProvider = Provider<TaskRepository>((ref) {
  return TaskRepository(ref.watch(appDatabaseProvider));
});

/// Every task, open and done. The Planner screen groups them; the home
/// dashboard picks out today's.
/// autoDispose: read fresh every time the screen opens.
final tasksProvider = FutureProvider.autoDispose<List<PlannerTask>>((ref) {
  return ref.watch(taskRepositoryProvider).getTasks();
});

final taskReminderServiceProvider = Provider<TaskReminderService>((ref) {
  final repository = ref.watch(taskRepositoryProvider);
  return TaskReminderService(
    loadTasks: repository.getTasks,
    // The one shared notification system (also used by savings).
    scheduler: ref.watch(reminderSchedulerProvider),
  );
});

/// Call after ANY task change (add, edit, done, delete, restore).
/// Reloads the task list and re-plans the reminder notifications.
/// Reminder sync runs in the background and NEVER throws: a
/// notification problem must not break saving a task.
void refreshTasks(WidgetRef ref) {
  ref.invalidate(tasksProvider);
  syncTaskReminders(ref.read(taskReminderServiceProvider));
}

void syncTaskReminders(TaskReminderService service) {
  service.sync().catchError((Object error) {
    debugPrint('Task reminder sync failed: $error');
  });
}
