import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/finance_report_repository.dart';
import '../../domain/finance_report.dart';

final financeReportRepositoryProvider = Provider<FinanceReportRepository>((ref) {
  return FinanceReportRepository(ref.watch(appDatabaseProvider));
});

final financeReportProvider = FutureProvider.family<FinanceReport, DateRange>((ref, range) {
  return ref.watch(financeReportRepositoryProvider).getReport(
    startDate: range.start,
    endDate: range.end,
  );
});

class DateRange {
  const DateRange({required this.start, required this.end});
  final DateTime start;
  final DateTime end;

  @override
  bool operator ==(Object other) => other is DateRange &&
      other.start.year == start.year && other.start.month == start.month &&
      other.start.day == start.day && other.end.year == end.year &&
      other.end.month == end.month && other.end.day == end.day;

  @override
  int get hashCode => Object.hash(start.year, start.month, start.day, end.year, end.month, end.day);
}
