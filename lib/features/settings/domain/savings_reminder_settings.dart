/// Names of the settings saved in the app_settings table.
///
/// EVERY key the app writes must be listed here, and the backup
/// validator (BackupFile) allows exactly these keys. Adding a setting
/// without adding it here once made real backups unrestorable
/// (duty_slip_employee_name, 2026-12-24).
class SettingKeys {
  SettingKeys._();

  static const String currency = 'currency';
  static const String savingsRemindersEnabled = 'savings_reminders_enabled';
  static const String savingsReminderTime = 'savings_reminder_time';
  static const String dutySlipEmployeeName = 'duty_slip_employee_name';
  static const String appTheme = 'app_theme';
  static const String appLanguage = 'app_language';

  static const Set<String> all = {
    currency,
    savingsRemindersEnabled,
    savingsReminderTime,
    dutySlipEmployeeName,
    appTheme,
    appLanguage,
  };
}

/// The person's choices for the daily savings reminder.
class SavingsReminderSettings {
  const SavingsReminderSettings({
    this.enabled = false,
    this.hour = defaultHour,
    this.minute = defaultMinute,
  });

  static const int defaultHour = 9;
  static const int defaultMinute = 0;

  final bool enabled;
  final int hour;
  final int minute;

  SavingsReminderSettings copyWith({bool? enabled, int? hour, int? minute}) {
    return SavingsReminderSettings(
      enabled: enabled ?? this.enabled,
      hour: hour ?? this.hour,
      minute: minute ?? this.minute,
    );
  }

  /// How the time is saved: '09:00' (24-hour, always 5 characters).
  String get timeKey => formatTime(hour, minute);

  /// How the time is shown: '9:00 AM'.
  String get timeLabel => displayTime(hour, minute);

  static String formatTime(int hour, int minute) =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// '09:00' -> (hour 9, minute 0). Null for anything else
  /// ('24:00', '9:00', '09:60', 'abc', ...).
  static ({int hour, int minute})? parseTime(String? text) {
    if (text == null) return null;
    final match = RegExp(r'^([01]\d|2[0-3]):([0-5]\d)$').firstMatch(text);
    if (match == null) return null;
    return (
      hour: int.parse(match.group(1)!),
      minute: int.parse(match.group(2)!),
    );
  }

  /// 9, 0 -> '9:00 AM'; 0, 5 -> '12:05 AM'; 13, 30 -> '1:30 PM'.
  static String displayTime(int hour, int minute) {
    final period = hour < 12 ? 'AM' : 'PM';
    final hour12 = hour % 12 == 0 ? 12 : hour % 12;
    return '$hour12:${minute.toString().padLeft(2, '0')} $period';
  }

  /// Builds the settings from the two saved texts. A missing or broken
  /// value falls back to the default (reminders off, 9:00 AM).
  static SavingsReminderSettings fromSaved({
    String? enabledText,
    String? timeText,
  }) {
    final time = parseTime(timeText);
    return SavingsReminderSettings(
      enabled: enabledText == '1',
      hour: time?.hour ?? defaultHour,
      minute: time?.minute ?? defaultMinute,
    );
  }
}

/// Where the on/off switch and the time are saved.
abstract class SavingsReminderSettingsStore {
  Future<SavingsReminderSettings> getSavingsReminders();
  Future<void> saveSavingsRemindersEnabled(bool enabled);
  Future<void> saveSavingsReminderTime(int hour, int minute);
}
