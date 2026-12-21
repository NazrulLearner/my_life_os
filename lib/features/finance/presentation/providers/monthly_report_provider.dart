import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/monthly_report_repository.dart';
import '../../domain/budget_month.dart';
import '../../domain/monthly_report.dart';

final monthlyReportRepositoryProvider = Provider<MonthlyReportRepository>((
  ref,
) {
  return MonthlyReportRepository(ref.watch(appDatabaseProvider));
});

/// One month's report. autoDispose: read fresh every time the screen
/// opens, so it never shows stale numbers after an edit elsewhere.
final monthlyReportProvider = FutureProvider.autoDispose
    .family<MonthlyReport, BudgetMonth>((ref, month) {
      return ref.watch(monthlyReportRepositoryProvider).getReport(month);
    });
