import '../../../core/utils/app_dates.dart';

/// Which part of time a budget month is in, compared with today.
enum BudgetMonthPhase { past, current, future }

/// One calendar month, like November 2026. Saved in the database as the
/// text 'YYYY-MM' (for example '2026-11').
///
/// Only real months exist: 01 to 12, years 2000 to 2100.
class BudgetMonth implements Comparable<BudgetMonth> {
  const BudgetMonth._(this.year, this.month);

  static const int minYear = 2000;
  static const int maxYear = 2100;

  static const List<String> _names = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December',
  ];

  final int year;
  final int month;

  /// Throws [ArgumentError] when the month is not a real month in range.
  factory BudgetMonth(int year, int month) {
    if (month < 1 || month > 12 || year < minYear || year > maxYear) {
      throw ArgumentError('Not a valid budget month: $year-$month');
    }
    return BudgetMonth._(year, month);
  }

  /// The month that contains [date].
  factory BudgetMonth.fromDate(DateTime date) =>
      BudgetMonth(date.year, date.month);

  /// '2026-11' -> BudgetMonth. Returns null for anything that is not exactly
  /// 'YYYY-MM' with a month from 01 to 12 (so '2026-13', '2026-00', '2026-1'
  /// and '2026-11-05' are all rejected).
  static BudgetMonth? tryParse(String text) {
    final match = RegExp(r'^(\d{4})-(0[1-9]|1[0-2])$').firstMatch(text);
    if (match == null) return null;
    final year = int.parse(match.group(1)!);
    if (year < minYear || year > maxYear) return null;
    return BudgetMonth._(year, int.parse(match.group(2)!));
  }

  /// '2026-11'
  String get key =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  /// 'November 2026'
  String get label => '${_names[month - 1]} $year';

  /// '2026-11-01'
  String get startDate => '$key-01';

  /// Last day of the month, for example '2026-11-30' (or '2028-02-29').
  String get endDate => AppDates.toDb(DateTime(year, month + 1, 0));

  bool get hasPrevious => !(year == minYear && month == 1);
  bool get hasNext => !(year == maxYear && month == 12);

  /// The month before, or null at the first supported month.
  BudgetMonth? get previous {
    if (!hasPrevious) return null;
    return month == 1 ? BudgetMonth._(year - 1, 12) : BudgetMonth._(year, month - 1);
  }

  /// The month after, or null at the last supported month.
  BudgetMonth? get next {
    if (!hasNext) return null;
    return month == 12 ? BudgetMonth._(year + 1, 1) : BudgetMonth._(year, month + 1);
  }

  /// [today] is 'YYYY-MM-DD'.
  BudgetMonthPhase phaseFor(String today) {
    final todayKey = today.substring(0, 7);
    final order = key.compareTo(todayKey);
    if (order < 0) return BudgetMonthPhase.past;
    if (order == 0) return BudgetMonthPhase.current;
    return BudgetMonthPhase.future;
  }

  /// The dates whose expenses count as "spent" in this month's budget:
  ///  - past month    -> the whole month
  ///  - current month -> the first day up to TODAY (later expenses are
  ///                     "upcoming" and are not counted yet)
  ///  - future month  -> null: nothing is counted
  ({String start, String end})? spendingWindow(String today) {
    switch (phaseFor(today)) {
      case BudgetMonthPhase.past:
        return (start: startDate, end: endDate);
      case BudgetMonthPhase.current:
        return (start: startDate, end: today);
      case BudgetMonthPhase.future:
        return null;
    }
  }

  @override
  int compareTo(BudgetMonth other) => key.compareTo(other.key);

  @override
  bool operator ==(Object other) =>
      other is BudgetMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => key;
}
