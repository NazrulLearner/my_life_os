import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../domain/finance_insights.dart';
import 'dashboard_section.dart';

/// A few plain-language observations about this month.
class InsightsCard extends StatelessWidget {
  const InsightsCard({super.key, required this.insights});

  final List<FinanceInsight> insights;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);

    return DashboardCard(
      title: 'Insights',
      icon: Icons.lightbulb_outline,
      child: insights.isEmpty
          ? const DashboardEmpty(
              message: 'Insights appear once you record some transactions.',
            )
          : Column(
              children: [
                for (final insight in insights)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          switch (insight.tone) {
                            InsightTone.good => Icons.check_circle_outline,
                            InsightTone.warning => Icons.warning_amber_rounded,
                            InsightTone.info => Icons.info_outline,
                          },
                          size: 20,
                          color: switch (insight.tone) {
                            InsightTone.good => colors.income,
                            InsightTone.warning => colors.upcoming,
                            InsightTone.info =>
                              theme.colorScheme.onSurfaceVariant,
                          },
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(insight.text,
                              style: theme.textTheme.bodyMedium),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
