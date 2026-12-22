import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../domain/dashboard_stats.dart';

/// This month at a glance: income vs expense as two big bars and a
/// big net number. Tap opens the Monthly Report, where the detail
/// (categories, last months) lives. Transfers and future dates are
/// already excluded by DashboardStats.
class MonthOverviewCard extends StatelessWidget {
  const MonthOverviewCard({
    super.key,
    required this.monthLabel,
    required this.totals,
    required this.onOpenReports,
  });

  final String monthLabel;
  final MonthTotals totals;
  final VoidCallback onOpenReports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final net = totals.netMinor;

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpenReports,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.calendar_month_outlined,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This month · $monthLabel',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  Icon(Icons.chevron_right, color: theme.colorScheme.outline),
                ],
              ),
              const SizedBox(height: 14),
              if (totals.isEmpty)
                Text(
                  'Nothing yet this month',
                  style: theme.textTheme.titleSmall?.copyWith(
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
                const SizedBox(height: 14),
                _PairedBar(
                  icon: Icons.arrow_upward,
                  label: 'Expenses',
                  amountMinor: totals.expenseMinor,
                  fraction: totals.expenseFraction,
                  color: colors.expense,
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        net >= 0 ? 'Net saved' : 'Over income',
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '${net > 0 ? '+' : ''}${Money.format(net)}',
                          style: theme.textTheme.headlineSmall?.copyWith(
                            color: net >= 0 ? colors.income : colors.expense,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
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
            Icon(icon, size: 18, color: color),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: theme.textTheme.titleSmall)),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  Money.format(amountMinor),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        DashboardBar(value: fraction, color: color, height: 16),
      ],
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
