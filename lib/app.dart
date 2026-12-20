import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'features/finance/presentation/providers/savings_reminder_provider.dart';
import 'features/planner/presentation/providers/task_provider.dart';
import 'routing/app_router.dart';

/// The root widget of My Life OS: sets the theme and the navigation.
/// It also refreshes the daily savings reminders and the task reminders
/// when the app opens or comes back to the front, so they stay up to date.
class MyLifeOsApp extends ConsumerStatefulWidget {
  const MyLifeOsApp({super.key});

  @override
  ConsumerState<MyLifeOsApp> createState() => _MyLifeOsAppState();
}

class _MyLifeOsAppState extends ConsumerState<MyLifeOsApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _syncReminders();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _syncReminders();
  }

  void _syncReminders() {
    syncSavingsReminders(ref.read(savingsReminderServiceProvider));
    syncTaskReminders(ref.read(taskReminderServiceProvider));
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      // Follows your phone's light/dark setting automatically.
      themeMode: ThemeMode.system,
      routerConfig: router,
    );
  }
}
