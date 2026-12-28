import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/settings_repository.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../domain/appearance_settings.dart';
import '../../domain/savings_reminder_settings.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(appDatabaseProvider));
});

/// The saved savings-reminder choices (on/off and time).
final savingsReminderSettingsProvider =
    FutureProvider.autoDispose<SavingsReminderSettings>((ref) {
      return ref.watch(settingsRepositoryProvider).getSavingsReminders();
    });

/// Theme + language, loaded from app_settings at start and saved
/// whenever the owner changes them in Settings.
final appearanceProvider =
    NotifierProvider<AppearanceNotifier, AppearanceSettings>(
      AppearanceNotifier.new,
    );

class AppearanceNotifier extends Notifier<AppearanceSettings> {
  @override
  AppearanceSettings build() {
    Future.microtask(_load);
    return const AppearanceSettings();
  }

  Future<void> _load() async {
    try {
      state = await ref.read(settingsRepositoryProvider).getAppearance();
    } catch (_) {
      // Defaults (green, English) stay if the read fails.
    }
  }

  Future<void> setTheme(AppThemeChoice theme) async {
    state = state.copyWith(theme: theme);
    await ref.read(settingsRepositoryProvider).saveTheme(theme);
  }

  Future<void> setLanguage(AppLanguage language) async {
    state = state.copyWith(language: language);
    await ref.read(settingsRepositoryProvider).saveLanguage(language);
  }
}
