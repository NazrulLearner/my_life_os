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
}
