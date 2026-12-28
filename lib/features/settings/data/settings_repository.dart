import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/i18n/language_scope.dart';
import '../domain/appearance_settings.dart';
import '../domain/savings_reminder_settings.dart';

/// Reads and writes the person's settings in the app_settings table
/// (a simple key -> value list). Needs no new migration.
class SettingsRepository implements SavingsReminderSettingsStore {
  SettingsRepository(this._appDatabase);
  final AppDatabase _appDatabase;

  Future<String?> _read(String key) async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'app_settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isEmpty ? null : rows.first['value'] as String?;
  }

  Future<void> _write(String key, String value) async {
    final db = await _appDatabase.database;
    await db.insert('app_settings', {
      'key': key,
      'value': value,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  @override
  Future<SavingsReminderSettings> getSavingsReminders() async {
    return SavingsReminderSettings.fromSaved(
      enabledText: await _read(SettingKeys.savingsRemindersEnabled),
      timeText: await _read(SettingKeys.savingsReminderTime),
    );
  }

  @override
  Future<void> saveSavingsRemindersEnabled(bool enabled) =>
      _write(SettingKeys.savingsRemindersEnabled, enabled ? '1' : '0');

  Future<AppearanceSettings> getAppearance() async {
    return AppearanceSettings.fromSaved(
      theme: await _read(SettingKeys.appTheme),
      language: await _read(SettingKeys.appLanguage),
    );
  }

  Future<void> saveTheme(AppThemeChoice theme) =>
      _write(SettingKeys.appTheme, theme.code);

  Future<void> saveLanguage(AppLanguage language) =>
      _write(SettingKeys.appLanguage, language.code);

  @override
  Future<void> saveSavingsReminderTime(int hour, int minute) => _write(
    SettingKeys.savingsReminderTime,
    SavingsReminderSettings.formatTime(hour, minute),
  );
}
