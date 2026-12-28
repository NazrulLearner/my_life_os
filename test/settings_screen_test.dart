import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/settings/domain/savings_reminder_settings.dart';
import 'package:my_life_os/features/settings/presentation/providers/settings_provider.dart';
import 'package:my_life_os/features/settings/presentation/screens/settings_screen.dart';

void main() {
  testWidgets('settings shows header, grouped sections and all rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          savingsReminderSettingsProvider.overrideWith(
            (ref) async => const SavingsReminderSettings(),
          ),
        ],
        child: const MaterialApp(home: SettingsScreen()),
      ),
    );
    await tester.pump();

    // Profile-style header.
    expect(find.text('My Life OS'), findsWidgets);
    expect(find.text('Version $appVersionLabel'), findsWidgets);

    // Appearance: theme choices + language.
    expect(find.text('Appearance'), findsOneWidget);
    expect(find.text('Green'), findsOneWidget);
    expect(find.text('Dark'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Language'), 200);
    expect(find.text('Language'), findsOneWidget);

    // Existing settings, grouped.
    await tester.scrollUntilVisible(find.text('Notifications'), 200);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Savings reminders'), findsOneWidget);
    expect(find.text('Security'), findsOneWidget);
    expect(find.text('App lock'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Data'), 200);
    expect(find.text('Data'), findsOneWidget);
    expect(find.text('Backup'), findsOneWidget);

    // About section (scroll it into view at 360px).
    await tester.scrollUntilVisible(find.text('Works offline'), 200);
    expect(find.text('About'), findsOneWidget);
    expect(find.text('Works offline'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
