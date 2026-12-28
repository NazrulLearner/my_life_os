import '../../../core/i18n/language_scope.dart';

/// The four looks the owner can pick in Settings.
enum AppThemeChoice {
  green('green'),
  blue('blue'),
  gold('gold'),
  dark('dark');

  const AppThemeChoice(this.code);
  final String code;

  static AppThemeChoice fromCode(String? code) => switch (code) {
    'blue' => AppThemeChoice.blue,
    'gold' => AppThemeChoice.gold,
    'dark' => AppThemeChoice.dark,
    _ => AppThemeChoice.green,
  };
}

/// Theme + language choices, saved in app_settings.
class AppearanceSettings {
  const AppearanceSettings({
    this.theme = AppThemeChoice.green,
    this.language = AppLanguage.en,
  });

  final AppThemeChoice theme;
  final AppLanguage language;

  AppearanceSettings copyWith({AppThemeChoice? theme, AppLanguage? language}) {
    return AppearanceSettings(
      theme: theme ?? this.theme,
      language: language ?? this.language,
    );
  }

  static AppearanceSettings fromSaved({String? theme, String? language}) {
    return AppearanceSettings(
      theme: AppThemeChoice.fromCode(theme),
      language: AppLanguage.fromCode(language),
    );
  }
}
