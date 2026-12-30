import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/home_ledger_repository.dart';
import '../../domain/home_ledger.dart';

/// Gives screens the barir hishab (home BDT book) repository.
final homeLedgerRepositoryProvider = Provider<HomeLedgerRepository>((ref) {
  return HomeLedgerRepository(ref.watch(appDatabaseProvider));
});

/// All home entries, budgets and unlinked remittances.
/// autoDispose: read fresh every time a screen opens.
final homeLedgerOverviewProvider =
    FutureProvider.autoDispose<HomeLedgerOverview>((ref) {
      return ref.watch(homeLedgerRepositoryProvider).getOverview();
    });

/// Call after ANY barir hishab change. Nothing personal is
/// refreshed: the home book never changes account balances,
/// budgets or reports.
void refreshHomeLedgerData(WidgetRef ref) {
  ref.invalidate(homeLedgerOverviewProvider);
}
