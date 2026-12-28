import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/loan_repository.dart';
import '../../domain/loan.dart';

/// Gives screens the Dena-Paona repository.
final loanRepositoryProvider = Provider<LoanRepository>((ref) {
  return LoanRepository(ref.watch(appDatabaseProvider));
});

/// All loans, open ones first. autoDispose: read fresh every time
/// the screen opens.
final loansProvider = FutureProvider.autoDispose<List<Loan>>((ref) {
  return ref.watch(loanRepositoryProvider).getLoans();
});

/// One loan with its payment history, by loan id.
final loanDetailProvider = FutureProvider.autoDispose.family<LoanDetail?, int>((
  ref,
  loanId,
) {
  return ref.watch(loanRepositoryProvider).getLoanDetail(loanId);
});

/// Names used before, for suggestions in the form.
final pastPersonsProvider = FutureProvider.autoDispose<List<String>>((ref) {
  return ref.watch(loanRepositoryProvider).getPastPersons();
});
