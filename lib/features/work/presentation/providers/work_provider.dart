import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/finance_refresh.dart';
import '../../data/work_repository.dart';
import '../../domain/work_entry.dart';
import '../../domain/work_job.dart';

/// Gives screens the work repository.
final workRepositoryProvider = Provider<WorkRepository>((ref) {
  return WorkRepository(ref.watch(appDatabaseProvider));
});

/// All work entries, newest first. autoDispose: read fresh every
/// time a screen opens.
final workEntriesProvider = FutureProvider.autoDispose<List<WorkEntry>>((ref) {
  return ref.watch(workRepositoryProvider).getEntries();
});

/// All job/company profiles, active first.
final workJobsProvider = FutureProvider.autoDispose<List<WorkJob>>((ref) {
  return ref.watch(workRepositoryProvider).getJobs();
});

/// Receipts of one entry, newest received first.
final workReceiptsProvider = FutureProvider.autoDispose
    .family<List<WorkReceipt>, int>((ref, entryId) {
      return ref.watch(workRepositoryProvider).getReceipts(entryId);
    });

/// People extra work was done for before, for form suggestions.
final pastWorkPeopleProvider = FutureProvider.autoDispose<List<String>>((ref) {
  return ref.watch(workRepositoryProvider).getPastPeople();
});

/// Call after ANY work change. Receipts post income transactions,
/// so finance balances/reports/dashboard can all change too.
void refreshWorkData(WidgetRef ref) {
  ref.invalidate(workEntriesProvider);
  ref.invalidate(workJobsProvider);
  ref.invalidate(workReceiptsProvider);
  ref.invalidate(pastWorkPeopleProvider);
  refreshAllFinanceData(ref);
}
