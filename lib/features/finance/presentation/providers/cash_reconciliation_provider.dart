import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/cash_reconciliation_repository.dart';
import '../../domain/cash_reconciliation.dart';

/// Gives screens the Cash milano repository.
final cashReconciliationRepositoryProvider =
    Provider<CashReconciliationRepository>((ref) {
      return CashReconciliationRepository(ref.watch(appDatabaseProvider));
    });

/// Active accounts with balances and last-count info.
/// autoDispose: read fresh every time the screen opens.
final cashMilanoAccountsProvider =
    FutureProvider.autoDispose<List<CashMilanoAccount>>((ref) {
      return ref.watch(cashReconciliationRepositoryProvider).getAccounts();
    });

/// Count history of one account, newest first.
final cashHistoryProvider = FutureProvider.autoDispose
    .family<List<CashReconciliation>, int>((ref, accountId) {
      return ref
          .watch(cashReconciliationRepositoryProvider)
          .getHistory(accountId: accountId);
    });
