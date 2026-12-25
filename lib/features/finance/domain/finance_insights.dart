import '../../../core/utils/app_dates.dart';
import 'finance_transaction.dart';

/// Small pure helpers over numbers that are already loaded.
/// Pure Dart: no database, no widgets. Nothing here is saved anywhere.
/// (The old insight lines went with the Finance Reports screen,
/// removed 2026-12-25.)
class FinanceInsights {
  FinanceInsights._();

  /// The saved-money share of income, as a whole percent, or null when there
  /// was no income. Negative when spending is above income.
  static int? savingRatePercent(int incomeMinor, int expenseMinor) {
    if (incomeMinor <= 0) return null;
    return ((incomeMinor - expenseMinor) * 100) ~/ incomeMinor;
  }

  /// Whole percent of [part] in [total] (0 when there is no total).
  static int sharePercent(int part, int total) {
    if (total <= 0) return 0;
    return (part * 100) ~/ total;
  }

  /// The latest [limit] transactions that have already happened, newest
  /// first, and how many future-dated ones are waiting.
  /// [transactions] must already be sorted newest first (as the repository
  /// returns them). [today] is 'YYYY-MM-DD'.
  static ({List<FinanceTransaction> recent, int upcomingCount}) recent(
    List<FinanceTransaction> transactions,
    String today, {
    int limit = 5,
  }) {
    final past = <FinanceTransaction>[];
    var upcoming = 0;
    for (final item in transactions) {
      final date = AppDates.toDb(item.occurredOn);
      if (date.compareTo(today) > 0) {
        upcoming++;
      } else if (past.length < limit) {
        past.add(item);
      }
    }
    return (recent: past, upcomingCount: upcoming);
  }
}
