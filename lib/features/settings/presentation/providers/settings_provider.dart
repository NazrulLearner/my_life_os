import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/settings_repository.dart';
import '../../domain/savings_reminder_settings.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(appDatabaseProvider));
});

/// The saved savings-reminder choices (on/off and time).
final savingsReminderSettingsProvider =
    FutureProvider.autoDispose<SavingsReminderSettings>((ref) {
  return ref.watch(settingsRepositoryProvider).getSavingsReminders();
});
