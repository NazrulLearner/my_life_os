import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/finance_insights.dart';
import '../../../domain/finance_report.dart';
import 'dashboard_section.dart';

/// Where this month's income came from (Salary, Dorji tailoring, ...).
class IncomeSourcesCard extends StatelessWidget {
  const IncomeSourcesCard({
    super.key,
    required this.report,
    required this.onOpenReports,
  });

  final FinanceReport report;
  final VoidCallback onOpenReports;

  static const int _maxRows = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = FinanceColors.of(context).income;
    final items = report.incomeByCategory;
    final shown = items.take(_maxRows).toList();

    return DashboardCard(
      title: 'Income by source',
      icon: Icons.account_tree_outlined,
      actionLabel: 'Reports',
      onAction: onOpenReports,
      child: items.isEmpty || report.incomeMinor == 0
          ? const DashboardEmpty(message: 'No income recorded this month.')
          : Column(
              children: [
                for (final item in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                item.categoryName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              Money.format(item.amountMinor),
                              style: theme.textTheme.labelLarge
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 38,
                              child: Text(
                                '${FinanceInsights.sharePercent(item.amountMinor, report.incomeMinor)}%',
                                textAlign: TextAlign.end,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        DashboardBar(
                          value: report.incomeMinor == 0
                              ? 0
                              : item.amountMinor / report.incomeMinor,
                          color: color,
                        ),
                      ],
                    ),
                  ),
                if (items.length > _maxRows)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      '+ ${items.length - _maxRows} more in Reports',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
