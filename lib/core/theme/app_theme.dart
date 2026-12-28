import 'package:flutter/material.dart';

import '../../features/settings/domain/appearance_settings.dart';
import 'finance_colors.dart';

/// Light and dark themes. Colors are generated from one "seed" color,
/// so changing the look later means changing just one line.
class AppTheme {
  AppTheme._();

  /// Seed colour per theme choice. Green is the original look;
  /// Dark is a deep navy dark theme.
  static Color seedFor(AppThemeChoice choice) => switch (choice) {
    AppThemeChoice.green => const Color(0xFF0F766E),
    AppThemeChoice.blue => const Color(0xFF1D4ED8),
    AppThemeChoice.gold => const Color(0xFFB45309),
    AppThemeChoice.dark => const Color(0xFF7DD3FC),
  };

  static ThemeData forChoice(AppThemeChoice choice) => _build(
    choice == AppThemeChoice.dark ? Brightness.dark : Brightness.light,
    seedFor(choice),
  );

  static ThemeData light() => forChoice(AppThemeChoice.green);
  static ThemeData dark() => forChoice(AppThemeChoice.dark);

  static ThemeData _build(Brightness brightness, Color seedColor) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: brightness,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
      // Every button is an easy tap target, including text buttons
      // (dialog Cancel/Delete, Restore, Try again).
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(64, 48)),
      ),
      // One card look everywhere, matching the dashboard cards:
      // soft surface, thin outline, generous corners, no shadow.
      cardTheme: CardThemeData(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      ),
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
      ),
      extensions: [
        brightness == Brightness.dark
            ? FinanceColors.dark
            : FinanceColors.light,
      ],
    );
  }
}
