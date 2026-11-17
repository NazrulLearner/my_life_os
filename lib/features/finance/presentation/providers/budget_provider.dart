import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/budget_repository.dart';
import '../../domain/budget.dart';
import '../../domain/budget_month.dart';

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository(ref.watch(appDatabaseProvider));
});

/// The budgets (and spending) of one month.
/// autoDispose: it is read fresh every time the Budgets screen opens, so new
/// transactions are always included.
final budgetSummaryProvider =
    FutureProvider.autoDispose.family<BudgetSummary, BudgetMonth>((ref, month) {
  return ref.watch(budgetRepositoryProvider).getSummary(month);
});
