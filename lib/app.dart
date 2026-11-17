import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_constants.dart';
import 'core/theme/app_theme.dart';
import 'routing/app_router.dart';

/// The root widget of My Life OS: sets the theme and the navigation.
class MyLifeOsApp extends ConsumerWidget {
  const MyLifeOsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
