import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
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
            icon: const Icon(Icons.ios_share),
            tooltip: context.tr('Export duty slip', 'ডিউটি স্লিপ এক্সপোর্ট'),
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
        ? context.tr('Rate not entered', 'রেট দেওয়া হয়নি')
        : switch (job.payType) {
            WorkPayType.hourly => context.tr(
              '${Money.format(job.rateMinor!)} per hour',
              'ঘণ্টায় ${Money.format(job.rateMinor!)}',
            ),
            WorkPayType.daily => context.tr(
              '${Money.format(job.rateMinor!)} per day',
              'দিনে ${Money.format(job.rateMinor!)}',
            ),
            WorkPayType.monthly => context.tr(
              '${Money.format(job.rateMinor!)} per month',
              'মাসে ${Money.format(job.rateMinor!)}',
            ),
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
                    if (!job.isActive)
                      Chip(label: Text(context.tr('Archived', 'আর্কাইভ করা'))),
                  ],
                ),
                const SizedBox(height: 8),
                if (job.site != null) line(Icons.place_outlined, job.site!),
                if (job.contactName != null)
                  line(
                    Icons.person_outline,
                    context.tr(
                      'Through ${job.contactName}',
                      '${job.contactName}-এর মাধ্যমে',
                    ),
                  ),
                if (job.contactPhone != null)
                  InkWell(
                    onTap: () async {
                      await Clipboard.setData(
                        ClipboardData(text: job.contactPhone!),
                      );
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              context.tr(
                                'Phone number copied.',
                                'ফোন নম্বর কপি করা হয়েছে।',
                              ),
                            ),
                          ),
                        );
                      }
                    },
                    child: line(
                      Icons.phone_outlined,
                      context.tr(
                        '${job.contactPhone}  (tap to copy)',
                        '${job.contactPhone}  (কপি করতে চাপুন)',
                      ),
                    ),
                  ),
                line(Icons.payments_outlined, rateText),
                if (job.overtimeRateMinor != null)
                  line(
                    Icons.schedule_outlined,
                    context.tr(
                      'Overtime ${Money.format(job.overtimeRateMinor!)} per hour',
                      'ওভারটাইম ঘণ্টায় ${Money.format(job.overtimeRateMinor!)}',
                    ),
                  ),
                line(
                  Icons.event_outlined,
                  context.tr(
                    'Pay: ${job.paySchedule.label} · next '
                        '${AppDates.display(AppDates.fromDb(nextPay))}',
                    'বেতন: ${switch (job.paySchedule) {
                          WorkPaySchedule.daily => 'প্রতিদিন',
                          WorkPaySchedule.weekly => 'সাপ্তাহিক',
                          WorkPaySchedule.every15Days => 'প্রতি 15 দিনে',
                          WorkPaySchedule.monthlyDate => 'মাসের নির্দিষ্ট তারিখে',
                        }} · পরের '
                        '${AppDates.display(AppDates.fromDb(nextPay))}',
                  ),
                ),
                line(
                  Icons.calendar_today_outlined,
                  context.tr(
                    'Started ${AppDates.display(AppDates.fromDb(job.startDate))}'
                        '${job.endDate != null ? ' · ended ${AppDates.display(AppDates.fromDb(job.endDate!))}' : ''}',
                    'শুরু ${AppDates.display(AppDates.fromDb(job.startDate))}'
                        '${job.endDate != null ? ' · শেষ ${AppDates.display(AppDates.fromDb(job.endDate!))}' : ''}',
                  ),
                ),
                if (job.note != null) line(Icons.note_outlined, job.note!),
                if (payDue) ...[
                  const SizedBox(height: 8),
                  Text(
                    context.tr(
                      'Pay day reached — ${Money.format(summary.owedMinor)} '
                          'still owed.',
                      'বেতনের দিন এসেছে — ${Money.format(summary.owedMinor)} '
                          'এখনো বাকি।',
                    ),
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
                  context.tr('This job so far', 'এই চাকরিতে এখন পর্যন্ত'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    stat(
                      context.tr('Duty days', 'ডিউটির দিন'),
                      '${summary.dutyDays}',
                    ),
                    stat(
                      context.tr('Hours', 'ঘণ্টা'),
                      WorkMath.formatMinutes(
                        summary.basicMinutes + summary.overtimeMinutes,
                      ),
                    ),
                    stat(
                      context.tr('Overtime', 'ওভারটাইম'),
                      WorkMath.formatMinutes(summary.overtimeMinutes),
                    ),
                    stat(
                      context.tr('Extra jobs', 'অতিরিক্ত কাজ'),
                      '${summary.extraJobs}',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    stat(
                      context.tr('Promised', 'প্রতিশ্রুত'),
                      Money.format(summary.promisedMinor),
                    ),
                    stat(
                      context.tr('Received', 'পাওয়া'),
                      Money.format(summary.receivedMinor),
                    ),
                    stat(
                      context.tr('Still owed', 'এখনো বাকি'),
                      Money.format(summary.owedMinor),
                    ),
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
              label: Text(context.tr('Edit', 'এডিট করুন')),
            ),
            OutlinedButton.icon(
              onPressed: () => _run(
                context,
                ref,
                () => ref
                    .read(workRepositoryProvider)
                    .setJobActive(job.id, isActive: !job.isActive),
                job.isActive
                    ? context.tr('Job archived.', 'চাকরি আর্কাইভ করা হয়েছে।')
                    : context.tr(
                        'Job is active again.',
                        'চাকরি আবার চালু করা হয়েছে।',
                      ),
              ),
              icon: Icon(
                job.isActive
                    ? Icons.archive_outlined
                    : Icons.unarchive_outlined,
              ),
              label: Text(
                job.isActive
                    ? context.tr('Archive (finished)', 'আর্কাইভ করুন (শেষ)')
                    : context.tr('Unarchive', 'আর্কাইভ থেকে ফেরান'),
              ),
            ),
            OutlinedButton.icon(
              onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: Text(
                      context.tr('Delete this job?', 'এই চাকরি মুছে ফেলবেন?'),
                    ),
                    content: Text(
                      context.tr(
                        'Only a job with no linked entries can be deleted. '
                            'If entries are linked, archive it instead so the '
                            'history stays.',
                        'শুধু যে চাকরির সঙ্গে কোনো এন্ট্রি যুক্ত নেই সেটাই '
                            'মোছা যাবে। এন্ট্রি যুক্ত থাকলে আর্কাইভ করুন, '
                            'তাহলে ইতিহাস থেকে যাবে।',
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        child: Text(context.tr('Cancel', 'বাতিল')),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Theme.of(context).colorScheme.error,
                        ),
                        onPressed: () => Navigator.of(context).pop(true),
                        child: Text(context.tr('Delete', 'মুছে ফেলুন')),
                      ),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await _run(
                    context,
                    ref,
                    () => ref.read(workRepositoryProvider).deleteJob(job.id),
                    context.tr('Job deleted.', 'চাকরি মুছে ফেলা হয়েছে।'),
                    pop: true,
                  );
                }
              },
              icon: const Icon(Icons.delete_outline),
              label: Text(context.tr('Delete', 'মুছে ফেলুন')),
            ),
          ],
        ),
      ],
    );
  }
}
