import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/budget.dart';
import 'dashboard_section.dart';

/// This month's budgets: how much of the limit is used.
class BudgetSummaryCard extends StatelessWidget {
  const BudgetSummaryCard({
    super.key,
    required this.summary,
    required this.onOpen,
  });

  final BudgetSummary summary;
  final VoidCallback onOpen;

  static const int _maxRows = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);

    if (summary.budgets.isEmpty) {
      return DashboardCard(
        title: 'Budget · ${summary.month.label}',
        icon: Icons.savings_outlined,
        child: DashboardEmpty(
          message: 'No budgets this month. Set a limit for a spending '
              'category to keep track.',
          buttonLabel: 'Set a budget',
          onPressed: onOpen,
        ),
      );
    }

    Color tone(double used) => used > 1
        ? colors.expense
        : used >= 0.8
            ? colors.upcoming
            : theme.colorScheme.primary;

    final overall = summary.totalBudgetMinor <= 0
        ? 0.0
        : summary.totalSpentMinor / summary.totalBudgetMinor;
    final sorted = [...summary.budgets]
      ..sort((a, b) => b.percentUsed.compareTo(a.percentUsed));

    return DashboardCard(
      title: 'Budget · ${summary.month.label}',
      icon: Icons.savings_outlined,
      actionLabel: 'Budgets',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Spent ${Money.format(summary.totalSpentMinor)} of '
                  '${Money.format(summary.totalBudgetMinor)}',
                  style: theme.textTheme.bodyMedium,
                ),
              ),
              Text(
                '${(overall * 100).round()}%',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: tone(overall),
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          DashboardBar(value: overall, color: tone(overall), height: 10),
          const SizedBox(height: 6),
          Text(
            summary.isOver
                ? 'Over by ${Money.format(-summary.remainingMinor)}'
                : '${Money.format(summary.remainingMinor)} left',
            style: theme.textTheme.bodySmall?.copyWith(
              color: summary.isOver
                  ? colors.expense
                  : theme.colorScheme.onSurfaceVariant,
              fontWeight: summary.isOver ? FontWeight.w700 : null,
            ),
          ),
          const SizedBox(height: 12),
          for (final item in sorted.take(_maxRows))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          item.categoryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                      Text(
                        '${item.percentUsed}%',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: tone(item.spentMinor / item.amountMinor),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  DashboardBar(
                    value: item.progress,
                    color: tone(item.spentMinor / item.amountMinor),
                    height: 6,
                  ),
                ],
              ),
            ),
          if (summary.budgets.length > _maxRows)
            Text(
              '+ ${summary.budgets.length - _maxRows} more budgets',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
