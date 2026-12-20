import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../domain/dashboard_stats.dart';

/// This month at a glance: income vs expense as proportional bars, the
/// net saved, and a 6-month mini bar chart. All from real transactions;
/// transfers and future dates are already excluded by DashboardStats.
class MonthOverviewCard extends StatelessWidget {
  const MonthOverviewCard({
    super.key,
    required this.monthLabel,
    required this.totals,
    required this.series,
    required this.onOpenReports,
  });

  final String monthLabel;
  final MonthTotals totals;
  final List<MonthBar> series;
  final VoidCallback onOpenReports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final net = totals.netMinor;

    return DashboardCard(
      title: monthLabel,
      icon: Icons.calendar_month_outlined,
      actionLabel: 'Reports',
      onAction: onOpenReports,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (totals.isEmpty)
            Text(
              'No income or expenses recorded yet this month.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            )
          else ...[
            _PairedBar(
              icon: Icons.arrow_downward,
              label: 'Income',
              amountMinor: totals.incomeMinor,
              fraction: totals.incomeFraction,
              color: colors.income,
            ),
            const SizedBox(height: 12),
            _PairedBar(
              icon: Icons.arrow_upward,
              label: 'Expenses',
              amountMinor: totals.expenseMinor,
              fraction: totals.expenseFraction,
              color: colors.expense,
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: Text(
                    net >= 0 ? 'Net saved' : 'Net spent over income',
                    style: theme.textTheme.labelLarge,
                  ),
                ),
                Text(
                  '${net > 0 ? '+' : ''}${Money.format(net)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: net >= 0 ? colors.income : colors.expense,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ],
          const Divider(height: 28),
          Text('Last 6 months', style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Row(
            children: [
              _LegendDot(color: colors.income, label: 'Income'),
              const SizedBox(width: 16),
              _LegendDot(color: colors.expense, label: 'Expenses'),
            ],
          ),
          const SizedBox(height: 12),
          _SixMonthChart(series: series),
          const SizedBox(height: 6),
          Text(
            'Counted up to today. Transfers are not included.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _PairedBar extends StatelessWidget {
  const _PairedBar({
    required this.icon,
    required this.label,
    required this.amountMinor,
    required this.fraction,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int amountMinor;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: theme.textTheme.labelMedium)),
            Text(
              Money.format(amountMinor),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        DashboardBar(value: fraction, color: color, height: 12),
      ],
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Hand-rolled paired bars: one income + one expense bar per month,
/// heights proportional to the biggest month in the series.
class _SixMonthChart extends StatelessWidget {
  const _SixMonthChart({required this.series});

  final List<MonthBar> series;

  static const double _chartHeight = 96;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final maxMinor = series.fold<int>(
      0,
      (max, month) => month.maxMinor > max ? month.maxMinor : max,
    );

    double barHeight(int amount) {
      if (maxMinor <= 0 || amount <= 0) return 0;
      // Keep tiny amounts visible as a small stub.
      return (_chartHeight * amount / maxMinor).clamp(3.0, _chartHeight);
    }

    return Semantics(
      label: 'Bar chart of income and expenses for the last 6 months',
      child: ExcludeSemantics(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final month in series)
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    SizedBox(
                      height: _chartHeight,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _Bar(
                            height: barHeight(month.incomeMinor),
                            color: colors.income,
                          ),
                          const SizedBox(width: 3),
                          _Bar(
                            height: barHeight(month.expenseMinor),
                            color: colors.expense,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      month.label,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: month.isCurrentMonth
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                        fontWeight: month.isCurrentMonth
                            ? FontWeight.w800
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.height, required this.color});

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 11,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
  }
}

/// Where this month's money went: top spending categories with
/// proportional bars, amounts and share percent.
class SpendingByCategoryCard extends StatelessWidget {
  const SpendingByCategoryCard({
    super.key,
    required this.shares,
    required this.onOpenReports,
  });

  final List<CategoryShare> shares;
  final VoidCallback onOpenReports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = FinanceColors.of(context);
    final palette = [
      scheme.primary,
      colors.transfer,
      colors.upcoming,
      scheme.tertiary,
      colors.expense,
    ];

    return DashboardCard(
      title: 'Spending by category',
      icon: Icons.pie_chart_outline,
      actionLabel: 'Reports',
      onAction: onOpenReports,
      child: shares.isEmpty
          ? Text(
              'No spending recorded yet this month.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            )
          : Column(
              children: [
                for (var i = 0; i < shares.length; i++)
                  Padding(
                    padding: EdgeInsets.only(
                      bottom: i == shares.length - 1 ? 0 : 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                shares[i].categoryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                            Text(
                              Money.format(shares[i].amountMinor),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 48,
                              child: Text(
                                '${shares[i].percent}%',
                                textAlign: TextAlign.end,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        DashboardBar(
                          value: shares[i].fractionOfTop,
                          color: palette[i % palette.length],
                          height: 8,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
