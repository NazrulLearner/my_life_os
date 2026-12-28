import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/finance_refresh.dart';
import '../../data/salary_slip_repository.dart';
import '../../domain/salary_slip.dart';

/// Gives screens the salary slip repository.
final salarySlipRepositoryProvider = Provider<SalarySlipRepository>((ref) {
  return SalarySlipRepository(ref.watch(appDatabaseProvider));
});

/// All salary slips with deductions, newest period first.
/// autoDispose: read fresh every time a screen opens.
final salarySlipsProvider = FutureProvider.autoDispose<List<SalarySlip>>((ref) {
  return ref.watch(salarySlipRepositoryProvider).getSlips();
});

/// One slip by id (null when deleted), for the detail screen.
final salarySlipDetailProvider = FutureProvider.autoDispose
    .family<SalarySlip?, int>((ref, id) {
      return ref.watch(salarySlipRepositoryProvider).getSlip(id);
    });

/// Call after ANY salary slip change. Marking received can create
/// or link income, and editing a received slip updates its linked
/// transaction, so finance balances/reports/dashboard follow too.
void refreshSalarySlipsData(WidgetRef ref) {
  ref.invalidate(salarySlipsProvider);
  ref.invalidate(salarySlipDetailProvider);
  refreshAllFinanceData(ref);
}
