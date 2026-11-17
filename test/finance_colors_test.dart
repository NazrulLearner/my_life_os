import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/theme/app_theme.dart';
import 'package:my_life_os/core/theme/finance_colors.dart';

void main() {
  test('light and dark themes both carry the finance colors', () {
    expect(AppTheme.light().extension<FinanceColors>(), FinanceColors.light);
    expect(AppTheme.dark().extension<FinanceColors>(), FinanceColors.dark);
  });

  test('income, expense and transfer colors are all different', () {
    for (final colors in [FinanceColors.light, FinanceColors.dark]) {
      expect({colors.income, colors.expense, colors.transfer, colors.upcoming}.length, 4);
    }
  });

  test('lerp between the two sets works and copyWith changes one color', () {
    final mid = FinanceColors.light.lerp(FinanceColors.dark, 0.5);
    expect(mid.income, Color.lerp(FinanceColors.light.income, FinanceColors.dark.income, 0.5));
    final changed = FinanceColors.light.copyWith(income: Colors.black);
    expect(changed.income, Colors.black);
    expect(changed.expense, FinanceColors.light.expense);
  });
}
