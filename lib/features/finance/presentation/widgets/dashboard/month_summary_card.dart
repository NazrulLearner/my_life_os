import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/finance_insights.dart';
import '../../../domain/finance_report.dart';
import 'dashboard_section.dart';

/// This month's income, expense and net cash flow.
class MonthSummaryCard extends StatelessWidget {
  const MonthSummaryCard({
    super.key,
    required this.monthLabel,
    required this.report,
    required this.onOpenReports,
  });

  final String monthLabel;
  final FinanceReport report;
  final VoidCallback onOpenReports;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final net = report.netCashFlowMinor;
    final netColor = net >= 0 ? colors.income : colors.expense;
    final rate =
        FinanceInsights.savingRatePercent(report.incomeMinor, report.expenseMinor);
    final spentFraction = report.incomeMinor > 0
        ? report.expenseMinor / report.incomeMinor
        : (report.expenseMinor > 0 ? 1.0 : 0.0);

    return DashboardCard(
      title: monthLabel,
      icon: Icons.calendar_month_outlined,
      actionLabel: 'Reports',
      onAction: onOpenReports,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.arrow_downward,
                  label: 'Income',
                  amount: report.incomeMinor,
                  color: colors.income,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _Stat(
                  icon: Icons.arrow_upward,
                  label: 'Expenses',
                  amount: report.expenseMinor,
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
            report.incomeMinor > 0
                ? 'Spent ${(spentFraction * 100).round()}% of income'
                : 'No income recorded yet',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: Text('Net cash flow', style: theme.textTheme.labelLarge),
              ),
              Text(
                '${net > 0 ? '+' : ''}${Money.format(net)}',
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
                    ? 'Saving rate $rate%'
                    : 'Spending is above income',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              'Counted up to today. Transfers are not included.',
              style: theme.textTheme.labelSmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int amount;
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
                  Money.format(amount),
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
