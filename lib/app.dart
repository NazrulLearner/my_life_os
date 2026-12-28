import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/i18n/language_scope.dart';
import 'core/theme/app_theme.dart';
import 'features/app_lock/presentation/providers/app_lock_provider.dart';
import 'features/app_lock/presentation/screens/lock_screen.dart';
import 'features/documents/presentation/providers/document_provider.dart';
import 'features/finance/presentation/providers/bill_provider.dart';
import 'features/finance/presentation/providers/savings_reminder_provider.dart';
import 'features/planner/presentation/providers/task_provider.dart';
import 'features/recurring/presentation/providers/recurring_provider.dart';
import 'features/settings/presentation/providers/settings_provider.dart';
import 'routing/app_router.dart';

/// The root widget of My Life OS: sets the theme and the navigation.
/// It also refreshes the savings, task, recurring (rent),
/// document expiry and bill due reminders
/// when the app opens or comes back to the front, so they stay up to date.
///
/// App lock: when the owner has turned it on, a PIN pad covers the app
/// on cold start and after the chosen time in the background, and a
/// plain cover hides the data in the recent-apps preview. The lock is
/// off by default and any loading problem fails open (unlocked).
class MyLifeOsApp extends ConsumerStatefulWidget {
  const MyLifeOsApp({super.key});

  @override
  ConsumerState<MyLifeOsApp> createState() => _MyLifeOsAppState();
}

class _MyLifeOsAppState extends ConsumerState<MyLifeOsApp>
    with WidgetsBindingObserver {
  /// True while the app is not in the foreground, so the recent-apps
  /// preview shows a plain cover instead of money data. This is used
  /// instead of FLAG_SECURE, which would also block the owner's own
  /// screenshots everywhere in the app.
  bool _obscured = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncReminders();
    // Read the saved lock state; the UI shows a neutral cover until
    // this finishes (it times out and fails open, never traps).
    Future.microtask(() => ref.read(appLockProvider.notifier).initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.resumed:
        setState(() => _obscured = false);
        lock.onResume();
        _syncReminders();
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        setState(() => _obscured = true);
        lock.onBackground();
      case AppLifecycleState.detached:
        break;
    }
  }

  void _syncReminders() {
    syncSavingsReminders(ref.read(savingsReminderServiceProvider));
    syncTaskReminders(ref.read(taskReminderServiceProvider));
    // Also creates this month's pending recurring months (ask first).
    syncRecurringReminders(ref.read(recurringReminderServiceProvider));
    syncDocumentReminders(ref.read(documentReminderServiceProvider));
    syncBillReminders(ref.read(billReminderServiceProvider));
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final lock = ref.watch(appLockProvider);
    final appearance = ref.watch(appearanceProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.forChoice(appearance.theme),
      darkTheme: AppTheme.forChoice(appearance.theme),
      themeMode: ThemeMode.light,
      routerConfig: router,
      builder: (context, child) {
        return LanguageScope(
          language: appearance.language,
          child: Stack(
            children: [
              child ?? const SizedBox.shrink(),
              // Neutral cover while the lock state loads: no data flash.
              if (!lock.ready) const _Cover(showSpinner: true),
              if (lock.ready && lock.locked) const LockScreen(),
              // Privacy cover for the recent-apps preview.
              if (_obscured && lock.settings.lockArmed) const _Cover(),
            ],
          ),
        );
      },
    );
  }
}

/// Plain full-screen cover with the app name; shows no personal data.
class _Cover extends StatelessWidget {
  const _Cover({this.showSpinner = false});

  final bool showSpinner;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.scaffoldBackgroundColor,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.lock_outline,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(AppConstants.appName, style: theme.textTheme.headlineSmall),
            if (showSpinner) ...[
              const SizedBox(height: 24),
              const CircularProgressIndicator(),
            ],
          ],
        ),
      ),
    );
  }
}
