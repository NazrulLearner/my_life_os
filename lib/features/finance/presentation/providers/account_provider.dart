import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/account_repository.dart';
import '../../domain/account.dart';

/// Gives screens the account repository.
final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return AccountRepository(ref.watch(appDatabaseProvider));
});

/// The list of active accounts with balances.
/// After saving or archiving an account, call
/// `ref.invalidate(accountsProvider)` so every screen reloads it.
final accountsProvider = FutureProvider<List<AccountWithBalance>>((ref) {
  return ref.watch(accountRepositoryProvider).getActiveAccountsWithBalance();
});

/// Archived accounts, shown in the Archived section of the Accounts
/// screen so they can be unarchived or deleted.
final archivedAccountsProvider =
    FutureProvider.autoDispose<List<AccountWithBalance>>((ref) {
      return ref
          .watch(accountRepositoryProvider)
          .getArchivedAccountsWithBalance();
    });
