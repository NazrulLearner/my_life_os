import 'package:flutter/material.dart';

/// Colors that always mean the same thing in Finance screens:
/// green = money in, red = money out, blue = transfer, amber = upcoming.
/// Reading them from one place keeps every screen consistent.
@immutable
class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({
    required this.income,
    required this.expense,
    required this.transfer,
    required this.upcoming,
  });

  final Color income;
  final Color expense;
  final Color transfer;
  final Color upcoming;

  static const FinanceColors light = FinanceColors(
    income: Color(0xFF1B7F4B),
    expense: Color(0xFFC62F3A),
    transfer: Color(0xFF2563A8),
    upcoming: Color(0xFF9A6200),
  );

  static const FinanceColors dark = FinanceColors(
    income: Color(0xFF5FD39A),
    expense: Color(0xFFFF8A91),
    transfer: Color(0xFF8DB9F0),
    upcoming: Color(0xFFF2B84B),
  );

  /// Short way to read them: `FinanceColors.of(context).income`.
  static FinanceColors of(BuildContext context) {
    return Theme.of(context).extension<FinanceColors>() ??
        (Theme.of(context).brightness == Brightness.dark ? dark : light);
  }

  @override
  FinanceColors copyWith({
    Color? income,
    Color? expense,
    Color? transfer,
    Color? upcoming,
  }) {
    return FinanceColors(
      income: income ?? this.income,
      expense: expense ?? this.expense,
      transfer: transfer ?? this.transfer,
      upcoming: upcoming ?? this.upcoming,
    );
  }

  @override
  FinanceColors lerp(ThemeExtension<FinanceColors>? other, double t) {
    if (other is! FinanceColors) return this;
    return FinanceColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      upcoming: Color.lerp(upcoming, other.upcoming, t)!,
    );
  }
}
