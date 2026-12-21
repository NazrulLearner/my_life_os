import 'package:flutter/material.dart';

import '../../../../core/utils/money.dart';
import '../../../work/domain/work_entry.dart';

/// Home card: this month's duty days and overtime, and how much is
/// still owed from work (all months, known promised amounts only).
class HomeWorkCard extends StatelessWidget {
  const HomeWorkCard({
    super.key,
    required this.monthLabel,
    required this.summary,
    required this.totalOwedMinor,
    required this.onOpen,
  });

  final String monthLabel;
  final WorkMonthSummary summary;
  final int totalOwedMinor;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasWork =
        summary.dutyDays > 0 || summary.extraJobs > 0 || totalOwedMinor > 0;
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
                  const Icon(Icons.work_outline),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Work · $monthLabel',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: 8),
              if (!hasWork)
                const Text(
                  'No work recorded this month yet. '
                  'Tap to record duty or extra work.',
                )
              else
                Text(
                  '${summary.dutyDays} duty '
                  '${summary.dutyDays == 1 ? 'day' : 'days'} · '
                  '${WorkMath.formatMinutes(summary.overtimeMinutes)} '
                  'overtime'
                  '${summary.extraJobs > 0 ? ' · ${summary.extraJobs} extra ${summary.extraJobs == 1 ? 'job' : 'jobs'}' : ''}'
                  '\nStill owed: ${Money.format(totalOwedMinor)}',
                ),
            ],
          ),
        ),
      ),
    );
  }
}
