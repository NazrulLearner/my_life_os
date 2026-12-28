import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/app_database.dart';
import 'package:my_life_os/core/i18n/language_scope.dart';
import 'package:my_life_os/core/theme/app_theme.dart';
import 'package:my_life_os/features/settings/data/settings_repository.dart';
import 'package:my_life_os/features/settings/domain/appearance_settings.dart';
import 'package:my_life_os/features/settings/domain/savings_reminder_settings.dart';
import 'package:my_life_os/features/settings/presentation/providers/settings_provider.dart';
import 'package:my_life_os/features/settings/presentation/screens/settings_screen.dart';

class _FakeSettingsRepository extends SettingsRepository {
  _FakeSettingsRepository() : super(AppDatabase.instance);

  AppearanceSettings saved = const AppearanceSettings(
    theme: AppThemeChoice.blue,
    language: AppLanguage.bn,
  );

  @override
  Future<AppearanceSettings> getAppearance() async => saved;

  @override
  Future<void> saveTheme(AppThemeChoice theme) async {
    saved = saved.copyWith(theme: theme);
  }

  @override
  Future<void> saveLanguage(AppLanguage language) async {
    saved = saved.copyWith(language: language);
  }
}

void main() {
  test('appearance parses saved codes and falls back safely', () {
    final parsed = AppearanceSettings.fromSaved(theme: 'gold', language: 'bn');
    expect(parsed.theme, AppThemeChoice.gold);
    expect(parsed.language, AppLanguage.bn);
    final fallback = AppearanceSettings.fromSaved(
      theme: 'junk',
      language: 'xx',
    );
    expect(fallback.theme, AppThemeChoice.green);
    expect(fallback.language, AppLanguage.en);
  });

  test('theme and language keys are allowed in backups', () {
    expect(SettingKeys.all, contains(SettingKeys.appTheme));
    expect(SettingKeys.all, contains(SettingKeys.appLanguage));
  });

  test('each theme choice builds, dark is dark', () {
    for (final choice in AppThemeChoice.values) {
      final theme = AppTheme.forChoice(choice);
      expect(
        theme.brightness,
        choice == AppThemeChoice.dark ? Brightness.dark : Brightness.light,
      );
    }
  });

  testWidgets('settings toggles theme and language and persists', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final fake = _FakeSettingsRepository();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsRepositoryProvider.overrideWithValue(fake),
          savingsReminderSettingsProvider.overrideWith(
            (ref) async => const SavingsReminderSettings(),
          ),
        ],
        child: Consumer(
          builder: (context, ref, _) {
            final appearance = ref.watch(appearanceProvider);
            return MaterialApp(
              theme: AppTheme.forChoice(appearance.theme),
              builder: (context, child) =>
                  LanguageScope(language: appearance.language, child: child!),
              home: const SettingsScreen(),
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Saved blue + Bangla loaded.
    expect(find.text('সেটিংস'), findsOneWidget);
    expect(find.text('নীল'), findsOneWidget);

    // Switch to gold.
    await tester.tap(find.text('সোনালি'));
    await tester.pumpAndSettle();
    expect(fake.saved.theme, AppThemeChoice.gold);

    // Switch language back to English.
    await tester.tap(find.text('ভাষা'));
    await tester.pumpAndSettle();
    expect(fake.saved.language, AppLanguage.en);
    expect(find.text('Settings'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
