/// Fixed values used across the whole app.
class AppConstants {
  AppConstants._();

  static const String appName = 'My Life OS';
  static const String databaseFileName = 'my_life_os.db';

  /// Currency used for now. Multiple currencies come later.
  static const String defaultCurrency = 'QAR';

  /// QAR has 100 dirhams in 1 riyal, so we store money as whole dirhams.
  static const int minorUnitsPerMajor = 100;
}
