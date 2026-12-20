import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/savings_repository.dart';
import '../../domain/savings_goal.dart';
import 'account_provider.dart';
import 'savings_reminder_provider.dart';

final savingsRepositoryProvider = Provider<SavingsRepository>((ref) {
  return SavingsRepository(ref.watch(appDatabaseProvider));
});

/// All goals that are not archived.
/// autoDispose: read fresh every time the screen opens.
final savingsGoalsProvider = FutureProvider.autoDispose<List<SavingsGoal>>((
  ref,
) {
  return ref.watch(savingsRepositoryProvider).getGoals();
});

/// One goal with its history and per-account amounts.
final savingsGoalDetailProvider = FutureProvider.autoDispose
    .family<GoalDetail, int>((ref, goalId) {
      return ref.watch(savingsRepositoryProvider).getDetail(goalId);
    });

/// Archived goals, shown in the Archived section of the Savings screen
/// so they can be unarchived or deleted.
final archivedSavingsGoalsProvider =
    FutureProvider.autoDispose<List<SavingsGoal>>((ref) {
      return ref.watch(savingsRepositoryProvider).getArchivedGoals();
    });

/// Call after ANY savings change. It reloads the goal list, the goal screen
/// and the accounts (the "Set aside" line on the account cards), and
/// refreshes the daily reminders so their amounts stay correct.
void invalidateSavingsData(WidgetRef ref) {
  ref.invalidate(savingsGoalsProvider);
  ref.invalidate(archivedSavingsGoalsProvider);
  ref.invalidate(savingsGoalDetailProvider);
  ref.invalidate(accountsProvider);
  syncSavingsReminders(ref.read(savingsReminderServiceProvider));
}
