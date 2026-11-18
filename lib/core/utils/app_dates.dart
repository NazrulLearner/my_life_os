/// Dates in My Life OS.
///
/// A transaction date is saved in the database as text 'YYYY-MM-DD'
/// (for example '2026-11-13'). That format sorts and compares correctly as
/// plain text, so "is this date after today?" is a simple comparison.
/// "Today" is always the date on your phone.
class AppDates {
  AppDates._();

  static const List<String> _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];

  /// DateTime -> '2026-11-13'
  static String toDb(DateTime date) {
    final year = date.year.toString().padLeft(4, '0');
    final month = date.month.toString().padLeft(2, '0');
    final day = date.day.toString().padLeft(2, '0');
    return '$year-$month-$day';
  }

  /// '2026-11-13' -> DateTime (midnight, local time)
  static DateTime fromDb(String value) {
    final parts = value.split('-');
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  /// Today's date as '2026-11-13'.
  static String today() => toDb(DateTime.now());

  /// DateTime -> '13 Nov 2026' (shown on screen)
  static String display(DateTime date) {
    return '${date.day} ${_monthNames[date.month - 1]} ${date.year}';
  }

  /// Monday of the week that contains [date] (midnight).
  static DateTime startOfWeek(DateTime date) {
    // Built from year/month/day (not Duration) so daylight-saving shifts
    // can never move the result to 23:00 of the day before.
    return DateTime(date.year, date.month, date.day - (date.weekday - 1));
  }

  /// Sunday of the week that contains [date] (midnight).
  static DateTime endOfWeek(DateTime date) {
    final start = startOfWeek(date);
    return DateTime(start.year, start.month, start.day + 6);
  }

  /// First day of the month that contains [date].
  static DateTime startOfMonth(DateTime date) =>
      DateTime(date.year, date.month, 1);

  /// Last day of the month that contains [date].
  static DateTime endOfMonth(DateTime date) =>
      DateTime(date.year, date.month + 1, 0);

  /// True only for a REAL calendar date written as 'YYYY-MM-DD'.
  /// '2026-02-30' and '2026-13-01' are not real dates.
  static bool isValidDbDate(String text) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(text);
    if (match == null) return false;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    return date.year == year && date.month == month && date.day == day;
  }

  /// Whole days from [fromDb] to [toDb] (both 'YYYY-MM-DD'). Negative when
  /// [toDb] is earlier. Calculated in UTC so daylight saving cannot matter.
  static int daysBetween(String fromDb, String toDb) {
    DateTime utc(String value) {
      final parts = value.split('-');
      return DateTime.utc(
        int.parse(parts[0]),
        int.parse(parts[1]),
        int.parse(parts[2]),
      );
    }

    return utc(toDb).difference(utc(fromDb)).inDays;
  }

  /// '2026-11-30' + 1 -> '2026-12-01'. [days] may be negative.
  /// Built from year/month/day (not Duration) so daylight saving can never
  /// shift the result.
  static String addDays(String dbDate, int days) {
    final date = fromDb(dbDate);
    return toDb(DateTime(date.year, date.month, date.day + days));
  }
}
