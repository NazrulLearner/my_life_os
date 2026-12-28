import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/i18n/language_scope.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/finance_insights.dart';
import '../../../domain/monthly_report.dart';
import 'dashboard_section.dart';

/// This month's income, expense and net, per currency.
///
/// Figures come from the Monthly Report, so currencies are never
/// added together (the old Finance Reports screen did that and was
/// removed 2026-12-25).
class MonthSummaryCard extends StatelessWidget {
  const MonthSummaryCard({
    super.key,
    required this.monthLabel,
    required this.totals,
    required this.onOpenMonthly,
  });

  final String monthLabel;
  final List<CurrencyTotals> totals;
  final VoidCallback onOpenMonthly;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = totals.where((t) => !t.isEmpty).toList();

    return DashboardCard(
      title: monthLabel,
      icon: Icons.calendar_month_outlined,
      actionLabel: context.tr('Monthly', 'মাসিক'),
      onAction: onOpenMonthly,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (visible.isEmpty)
            Text(
              context.tr(
                'Nothing recorded this month.',
                'এই মাসে কিছু লেখা হয়নি।',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else
            for (var i = 0; i < visible.length; i++) ...[
              if (i > 0) const Divider(height: 28),
              _CurrencySummary(totals: visible[i]),
            ],
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              context.tr(
                'Counted up to today. Transfers are not included.',
                'আজ পর্যন্ত ধরা হয়েছে। ট্রান্সফার ধরা হয়নি।',
              ),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CurrencySummary extends StatelessWidget {
  const _CurrencySummary({required this.totals});

  final CurrencyTotals totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final net = totals.netMinor;
    final netColor = net >= 0 ? colors.income : colors.expense;
    final rate = FinanceInsights.savingRatePercent(
      totals.incomeMinor,
      totals.expenseMinor,
    );
    final spentFraction = totals.incomeMinor > 0
        ? totals.expenseMinor / totals.incomeMinor
        : (totals.expenseMinor > 0 ? 1.0 : 0.0);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: _Stat(
                icon: Icons.arrow_downward,
                label: context.tr('Income', 'আয়'),
                amount: totals.incomeMinor,
                currency: totals.currency,
                color: colors.income,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Stat(
                icon: Icons.arrow_upward,
                label: context.tr('Expenses', 'খরচ'),
                amount: totals.expenseMinor,
                currency: totals.currency,
                color: colors.expense,
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        DashboardBar(
          value: spentFraction,
          color: spentFraction > 1 ? colors.expense : colors.income,
          height: 10,
        ),
        const SizedBox(height: 6),
        Text(
          totals.incomeMinor > 0
              ? context.tr(
                  'Spent ${(spentFraction * 100).round()}% of income',
                  'আয়ের ${(spentFraction * 100).round()}% খরচ হয়েছে',
                )
              : context.tr('No income recorded yet', 'এখনো আয় লেখা হয়নি'),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const Divider(height: 24),
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Net cash flow', 'নেট টাকা আসা-যাওয়া'),
                style: theme.textTheme.labelLarge,
              ),
            ),
            Text(
              '${net > 0 ? '+' : ''}${Money.format(net, currency: totals.currency)}',
              style: theme.textTheme.titleMedium?.copyWith(
                color: netColor,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        if (rate != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              rate >= 0
                  ? context.tr('Saving rate $rate%', 'সঞ্চয়ের হার $rate%')
                  : context.tr(
                      'Spending is above income',
                      'খরচ আয়ের চেয়ে বেশি',
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.label,
    required this.amount,
    required this.currency,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int amount;
  final String currency;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: color.withValues(alpha: 0.14),
          foregroundColor: color,
          child: Icon(icon, size: 18),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.labelMedium),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money.format(amount, currency: currency),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
