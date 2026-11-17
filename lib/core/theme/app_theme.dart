import 'package:flutter/material.dart';

import 'finance_colors.dart';

/// Light and dark themes. Colors are generated from one "seed" color,
/// so changing the look later means changing just one line.
class AppTheme {
  AppTheme._();

  /// Deep professional teal.
  static const Color _seedColor = Color(0xFF0F766E);

  static ThemeData light() => _build(Brightness.light);
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: _seedColor,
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
      extensions: [
        brightness == Brightness.dark ? FinanceColors.dark : FinanceColors.light,
      ],
    );
  }
}
