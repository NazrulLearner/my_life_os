import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/utils/app_dates.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/savings_plan.dart';
import 'dashboard_section.dart';

/// Savings goals at a glance: total progress and the goals closest to
/// their deadline.
class SavingsOverviewCard extends StatelessWidget {
  const SavingsOverviewCard({
    super.key,
    required this.summary,
    required this.onOpen,
  });

  final SavingsSummary summary;
  final VoidCallback onOpen;

  static const int _maxRows = 3;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);

    if (summary.isEmpty) {
      return DashboardCard(
        title: 'Savings goals',
        icon: Icons.flag_outlined,
        child: DashboardEmpty(
          message: 'Create a goal, like an emergency fund, and set money '
              'aside for it.',
          buttonLabel: 'Create a goal',
          onPressed: onOpen,
        ),
      );
    }

    final today = AppDates.today();
    final hasActive = summary.active.isNotEmpty;

    return DashboardCard(
      title: 'Savings goals',
      icon: Icons.flag_outlined,
      actionLabel: 'Open',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (hasActive) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${Money.format(summary.totalSavedMinor)} of '
                    '${Money.format(summary.totalTargetMinor)}',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                Text(
                  '${summary.percent}%',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DashboardBar(
              value: summary.progress,
              color: theme.colorScheme.primary,
              height: 10,
            ),
            if (summary.combinedDailyMinor > 0) ...[
              const SizedBox(height: 12),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer
                      .withValues(alpha: 0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.today_outlined,
                        size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Save ${Money.format(summary.combinedDailyMinor)} a day',
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final item in summary.active.take(_maxRows))
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.goal.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                        Text(
                          item.goal.deadlineLabel(today) ?? item.plan.statusLabel,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: item.plan.status == GoalStatus.overdue
                                ? colors.expense
                                : theme.colorScheme.onSurfaceVariant,
                            fontWeight: item.plan.status == GoalStatus.overdue
                                ? FontWeight.w700
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${item.goal.percent}%',
                          style: theme.textTheme.labelSmall
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    DashboardBar(
                      value: item.goal.progress,
                      color: item.plan.status == GoalStatus.overdue
                          ? colors.expense
                          : theme.colorScheme.primary,
                      height: 6,
                    ),
                  ],
                ),
              ),
            if (summary.active.length > _maxRows)
              Text(
                '+ ${summary.active.length - _maxRows} more goals',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
          ] else
            Row(
              children: [
                Icon(Icons.check_circle, color: colors.income, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'All ${summary.completedCount} '
                    '${summary.completedCount == 1 ? 'goal is' : 'goals are'} completed.',
                  ),
                ),
              ],
            ),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              'Savings stay inside your accounts. Nothing is deducted.',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}
