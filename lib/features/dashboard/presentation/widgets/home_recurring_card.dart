import 'package:flutter/material.dart';

import '../../../finance/domain/budget.dart';
import '../../../recurring/domain/recurring.dart';

/// Home card: recurring ask-first status — how many months are
/// waiting for confirmation, the next fixed due (rent), and this
/// month's Food budget spent vs budget when one is set. Tapping
/// opens Recurring. Nothing here posts anything.
class HomeRecurringCard extends StatelessWidget {
  const HomeRecurringCard({
    super.key,
    required this.overview,
    required this.foodBudget,
    required this.onOpen,
  });

  final RecurringOverview overview;
  final Budget? foodBudget;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final attention = overview.attention;
    final nextFixed = overview.nextFixedDue;
    final food = foodBudget;
    final hasRules = overview.rules.isNotEmpty;

    final lines = <String>[
      if (!hasRules)
        'Add Salary (varies) or Room rent (10th) and the app will '
            'ask first each month — nothing posts by itself.'
      else if (attention.isEmpty)
        'Nothing waiting. All confirmed or skipped this month.'
      else
        '${attention.length} waiting for you: '
            '${attention.map((item) => item.rule.title).join(', ')}',
      if (nextFixed != null)
        RecurringMath.pendingLabel(nextFixed, overview.today),
      if (food != null) RecurringMath.foodBudgetLabel(food),
    ];

    return Card(
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.repeat_outlined),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Recurring',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (attention.isNotEmpty)
                    Badge(
                      label: Text('${attention.length}'),
                      child: const Icon(Icons.notifications_outlined),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 8),
              Text(lines.join('\n')),
              if (food != null) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: food.progress,
                  color: food.isOver ? theme.colorScheme.error : null,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
