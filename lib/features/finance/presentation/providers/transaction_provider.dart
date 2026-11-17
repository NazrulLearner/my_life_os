import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/transaction_repository.dart';
import '../../domain/finance_transaction.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(appDatabaseProvider));
});

/// The transaction list, newest first.
/// After saving a transaction, call `ref.invalidate(transactionsProvider)`
/// AND `ref.invalidate(accountsProvider)` so the list, the account balances
/// and the Finance total all refresh.
final transactionsProvider = FutureProvider<List<FinanceTransaction>>((ref) {
  return ref.watch(transactionRepositoryProvider).getTransactions();
});
