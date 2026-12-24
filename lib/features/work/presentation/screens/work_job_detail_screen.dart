import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../domain/work_entry.dart';
import '../../domain/work_job.dart';
import '../providers/work_provider.dart';

/// One job profile: details, totals of its linked entries, next pay
/// date, and edit / archive / delete actions. The job is re-read
/// from the provider so edits show at once.
class WorkJobDetailScreen extends ConsumerWidget {
  const WorkJobDetailScreen({super.key, required this.job});

  final WorkJob job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jobs = ref.watch(workJobsProvider);
    final entries = ref.watch(workEntriesProvider);
    final current = jobs.maybeWhen(
      data: (list) {
        for (final item in list) {
          if (item.id == job.id) return item;
        }
        return job;
      },
      orElse: () => job,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(current.company),
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'Export slip',
            onPressed: () =>
                context.push(AppRoutes.workSlipExport, extra: current),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: AsyncBody(
                value: entries,
                action: 'load this job',
                onRetry: () => ref.invalidate(workEntriesProvider),
                builder: (list) => _Body(job: current, entries: list),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.job, required this.entries});

  final WorkJob job;
  final List<WorkEntry> entries;

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
    String done, {
    bool pop = false,
  }) async {
    try {
      await action();
      refreshWorkData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      if (pop) Navigator.of(context).pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'change the job')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final summary = WorkJobSummary.from(entries, job.id);
    final today = AppDates.today();
    final nextPay = WorkJobMath.nextPayDate(job, today);
    final payDue = WorkJobMath.isPayDue(
      job,
      today,
      owedMinor: summary.owedMinor,
    );
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
    Widget stat(String label, String value) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );

    final rateText = job.rateMinor == null
        ? 'Rate not entered'
        : switch (job.payType) {
            WorkPayType.hourly => '${Money.format(job.rateMinor!)} per hour',
            WorkPayType.daily => '${Money.format(job.rateMinor!)} per day',
            WorkPayType.monthly => '${Money.format(job.rateMinor!)} per month',
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.business_outlined),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        job.company,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (!job.isActive) const Chip(label: Text('Archived')),
                  ],
                ),
                const SizedBox(height: 8),
                if (job.site != null) line(Icons.place_outlined, job.site!),
                if (job.contactName != null)
                  line(Icons.person_outline, 'Through ${job.contactName}'),
                if (job.contactPhone != null)
                  InkWell(
                    onTap: () async {
                      await Clipboard.setData(
                        ClipboardData(text: job.contactPhone!),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Phone number copied.')),
                        );
                      }
                    },
                    child: line(
                      Icons.phone_outlined,
                      '${job.contactPhone}  (tap to copy)',
                    ),
                  ),
                line(Icons.payments_outlined, rateText),
                if (job.overtimeRateMinor != null)
                  line(
                    Icons.schedule_outlined,
                    'Overtime ${Money.format(job.overtimeRateMinor!)} per hour',
                  ),
                line(
                  Icons.event_outlined,
                  'Pay: ${job.paySchedule.label} · next '
                  '${AppDates.display(AppDates.fromDb(nextPay))}',
                ),
                line(
                  Icons.calendar_today_outlined,
                  'Started ${AppDates.display(AppDates.fromDb(job.startDate))}'
                  '${job.endDate != null ? ' · ended ${AppDates.display(AppDates.fromDb(job.endDate!))}' : ''}',
                ),
                if (job.note != null) line(Icons.note_outlined, job.note!),
                if (payDue) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Pay day reached — ${Money.format(summary.owedMinor)} '
                    'still owed.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'This job so far',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    stat('Duty days', '${summary.dutyDays}'),
                    stat(
                      'Hours',
                      WorkMath.formatMinutes(
                        summary.basicMinutes + summary.overtimeMinutes,
                      ),
                    ),
                    stat(
                      'Overtime',
                      WorkMath.formatMinutes(summary.overtimeMinutes),
                    ),
                    stat('Extra jobs', '${summary.extraJobs}'),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    stat('Promised', Money.format(summary.promisedMinor)),
                    stat('Received', Money.format(summary.receivedMinor)),
                    stat('Still owed', Money.format(summary.owedMinor)),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: () async {
                await context.push(AppRoutes.workJobForm, extra: job);
                refreshWorkData(ref);
              },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Edit'),
            ),
            OutlinedButton.icon(
              onPressed: () => _run(
                context,
                ref,
                () => ref
                    .read(workRepositoryProvider)
                    .setJobActive(job.id, isActive: !job.isActive),
                job.isActive ? 'Job archived.' : 'Job is active again.',
              ),
              icon: Icon(
                job.isActive
                    ? Icons.archive_outlined
                    : Icons.unarchive_outlined,
              ),
              label: Text(job.isActive ? 'Archive (finished)' : 'Unarchive'),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Delete this job?'),
                    content: const Text(
                      'Only a job with no linked entries can be deleted. '
                      'If entries are linked, archive it instead so the '
                      'history stays.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: () => Navigator.of(context).pop(true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await _run(
                    context,
                    ref,
                    () => ref.read(workRepositoryProvider).deleteJob(job.id),
                    'Job deleted.',
                    pop: true,
                  );
                }
              },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete'),
            ),
          ],
        ),
      ],
    );
  }
}
