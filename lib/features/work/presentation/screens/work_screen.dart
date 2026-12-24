import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/domain/budget_month.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../domain/work_entry.dart';
import '../../domain/work_job.dart';
import '../providers/work_provider.dart';
import '../widgets/receipt_dialog.dart';

/// Work: duty days (basic 10 hours + overtime, Friday is the weekly
/// holiday) and extra jobs, with promised vs received money and who
/// still owes what. Rates are never assumed: money totals only come
/// from amounts that were entered.
class WorkScreen extends ConsumerStatefulWidget {
  const WorkScreen({super.key});

  @override
  ConsumerState<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends ConsumerState<WorkScreen> {
  late String _monthKey;

  @override
  void initState() {
    super.initState();
    _monthKey = AppDates.today().substring(0, 7);
  }

  void _moveMonth(int delta) {
    final parts = _monthKey.split('-');
    final moved = DateTime(int.parse(parts[0]), int.parse(parts[1]) + delta);
    setState(() {
      _monthKey =
          '${moved.year.toString().padLeft(4, '0')}-'
          '${moved.month.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _openJobForm([WorkJob? job]) async {
    await context.push(AppRoutes.workJobForm, extra: job);
    if (mounted) refreshWorkData(ref);
  }

  Future<void> _openJob(WorkJob job) async {
    await context.push(AppRoutes.workJobDetail, extra: job);
    if (mounted) refreshWorkData(ref);
  }

  Future<void> _openForm({WorkEntry? entry, WorkKind? kind}) async {
    await context.push(
      AppRoutes.workEntryForm,
      extra: (entry: entry, kind: kind),
    );
    if (mounted) refreshWorkData(ref);
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      if (!mounted) return;
      refreshWorkData(ref);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'save the work')),
        ),
      );
    }
  }

  Future<void> _confirmDelete(WorkEntry entry) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this work entry?'),
        content: Text(
          entry.receiptCount > 0
              ? 'This also deletes ${entry.receiptCount} '
                    '${entry.receiptCount == 1 ? 'payment' : 'payments'} '
                    '(${Money.format(entry.receivedMinor)}) and the income '
                    'recorded for them. This cannot be undone. '
                    'Tip: export a backup first.'
              : 'This cannot be undone. Tip: export a backup first.',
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
    if (confirmed == true) {
      await _run(
        () => ref.read(workRepositoryProvider).deleteEntry(entry.id),
        'Work entry deleted.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final entries = ref.watch(workEntriesProvider);
    final jobs = ref.watch(workJobsProvider);
    final today = AppDates.today();
    final monthLabel = BudgetMonth.tryParse(_monthKey)!.label;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Work'),
        actions: [
          IconButton(
            icon: const Icon(Icons.receipt_long),
            tooltip: 'Export slip',
            onPressed: () => context.push(AppRoutes.workSlipExport),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(kind: WorkKind.extra),
        icon: const Icon(Icons.add),
        label: const Text('Extra work'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(workEntriesProvider);
          ref.invalidate(workJobsProvider);
          try {
            await ref.read(workEntriesProvider.future);
          } catch (_) {
            // The card below shows its own error.
          }
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: AsyncBody(
                  value: entries,
                  action: 'load your work',
                  onRetry: () => ref.invalidate(workEntriesProvider),
                  builder: (list) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _TodayCard(
                        today: today,
                        entry: WorkMath.dutyOn(list, today),
                        onSetOvertime: (minutes) => _run(
                          () => ref
                              .read(workRepositoryProvider)
                              .setDutyDay(today, overtimeMinutes: minutes),
                          'Duty saved.',
                        ),
                        onUndo: () => _run(
                          () => ref
                              .read(workRepositoryProvider)
                              .removeDutyDay(today),
                          'Duty removed.',
                        ),
                        onAddExtra: () => _openForm(kind: WorkKind.extra),
                      ),
                      const SizedBox(height: 16),
                      _JobsSection(
                        jobs: jobs,
                        entries: list,
                        today: today,
                        onAddJob: () => _openJobForm(),
                        onOpenJob: _openJob,
                        onUnarchive: (job) => _run(
                          () => ref
                              .read(workRepositoryProvider)
                              .setJobActive(job.id, isActive: true),
                          'Job is active again.',
                        ),
                      ),
                      const SizedBox(height: 16),
                      _MonthCard(
                        monthLabel: monthLabel,
                        summary: WorkMonthSummary.from(list, _monthKey),
                        totalOwedMinor: WorkMonthSummary.totalOwed(list),
                        onPrevious: () => _moveMonth(-1),
                        onNext: () => _moveMonth(1),
                      ),
                      const SizedBox(height: 16),
                      _EntryList(
                        entries: list,
                        onReceive: (entry) =>
                            showReceiptDialog(context, ref, entry: entry),
                        onEdit: (entry) => _openForm(entry: entry),
                        onDelete: _confirmDelete,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({
    required this.today,
    required this.entry,
    required this.onSetOvertime,
    required this.onUndo,
    required this.onAddExtra,
  });

  final String today;
  final WorkEntry? entry;
  final ValueChanged<int> onSetOvertime;
  final VoidCallback onUndo;
  final VoidCallback onAddExtra;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isFriday = WorkMath.isFriday(today);
    final overtime = entry?.overtimeMinutes ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.work_outline),
                const SizedBox(width: 8),
                Text(
                  'Today · ${AppDates.display(AppDates.fromDb(today))}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (isFriday && entry == null) ...[
              const Text(
                'Friday — weekly holiday. No duty today. '
                'Extra work can still be recorded.',
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onAddExtra,
                icon: const Icon(Icons.add),
                label: const Text('Add extra work'),
              ),
            ] else if (entry == null) ...[
              const Text('Basic duty is 10 hours, starting 5 AM.'),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: () => onSetOvertime(0),
                icon: const Icon(Icons.check),
                label: const Text('Basic duty done'),
              ),
            ] else ...[
              Row(
                children: [
                  Icon(
                    Icons.check_circle,
                    color: theme.colorScheme.primary,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Basic duty done '
                      '(${WorkMath.formatMinutes(entry!.basicMinutes)})'
                      '${overtime > 0 ? ' + ${WorkMath.formatMinutes(overtime)} overtime' : ''}',
                    ),
                  ),
                  TextButton(onPressed: onUndo, child: const Text('Undo')),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  const Expanded(child: Text('Overtime')),
                  IconButton(
                    tooltip: 'Less overtime',
                    onPressed: overtime <= 0
                        ? null
                        : () => onSetOvertime(overtime - 30),
                    icon: const Icon(Icons.remove_circle_outline),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      WorkMath.formatMinutes(overtime),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    tooltip: 'More overtime',
                    onPressed: overtime >= 720
                        ? null
                        : () => onSetOvertime(overtime + 30),
                    icon: const Icon(Icons.add_circle_outline),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Job/company profiles entered once; daily duty links to them.
class _JobsSection extends StatelessWidget {
  const _JobsSection({
    required this.jobs,
    required this.entries,
    required this.today,
    required this.onAddJob,
    required this.onOpenJob,
    required this.onUnarchive,
  });

  final AsyncValue<List<WorkJob>> jobs;
  final List<WorkEntry> entries;
  final String today;
  final VoidCallback onAddJob;
  final ValueChanged<WorkJob> onOpenJob;
  final ValueChanged<WorkJob> onUnarchive;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Jobs',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: onAddJob,
              icon: const Icon(Icons.add),
              label: const Text('Add job'),
            ),
          ],
        ),
        jobs.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) =>
              Text(ErrorText.friendly(error, action: 'load jobs')),
          data: (list) {
            final active = list.where((j) => j.isActive).toList();
            final archived = list.where((j) => !j.isActive).toList();
            if (list.isEmpty) {
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    'No job added yet. Add your company once — '
                    'site, contact, rate and pay day — and daily '
                    'duty will use it automatically.',
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final job in active) _jobCard(context, job),
                if (archived.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Archived jobs',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final job in archived)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.archive_outlined),
                        title: Text(
                          job.company,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          job.site ?? 'Finished job',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          onPressed: () => onUnarchive(job),
                          child: const Text('Unarchive'),
                        ),
                        onTap: () => onOpenJob(job),
                      ),
                    ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _jobCard(BuildContext context, WorkJob job) {
    final theme = Theme.of(context);
    final summary = WorkJobSummary.from(entries, job.id);
    final nextPay = WorkJobMath.nextPayDate(job, today);
    final payDue = WorkJobMath.isPayDue(
      job,
      today,
      owedMinor: summary.owedMinor,
    );
    final rate = job.rateMinor == null
        ? job.payType.label
        : switch (job.payType) {
            WorkPayType.hourly => '${Money.format(job.rateMinor!)}/hour',
            WorkPayType.daily => '${Money.format(job.rateMinor!)}/day',
            WorkPayType.monthly => '${Money.format(job.rateMinor!)}/month',
          };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ListTile(
          leading: const Icon(Icons.business_outlined),
          title: Text(
            job.company,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            [
              if (job.site != null) job.site!,
              rate,
              'next pay ${AppDates.display(AppDates.fromDb(nextPay))}',
              if (summary.owedMinor > 0)
                'owed ${Money.format(summary.owedMinor)}',
            ].join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: payDue
                ? TextStyle(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w700,
                  )
                : null,
          ),
          trailing: payDue
              ? Icon(
                  Icons.notifications_active_outlined,
                  color: theme.colorScheme.error,
                )
              : const Icon(Icons.chevron_right),
          onTap: () => onOpenJob(job),
        ),
      ),
    );
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.monthLabel,
    required this.summary,
    required this.totalOwedMinor,
    required this.onPrevious,
    required this.onNext,
  });

  final String monthLabel;
  final WorkMonthSummary summary;
  final int totalOwedMinor;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: onPrevious,
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    monthLabel,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: onNext,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                stat('Duty days', '${summary.dutyDays}'),
                stat(
                  'Duty hours',
                  WorkMath.formatMinutes(summary.totalDutyMinutes),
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
            if (totalOwedMinor != summary.owedMinor) ...[
              const SizedBox(height: 8),
              Text(
                'Still owed from all months: ${Money.format(totalOwedMinor)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (summary.owedByPerson.isNotEmpty) ...[
              const Divider(height: 24),
              Text(
                'Who still owes',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              for (final owed in summary.owedByPerson)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          owed.person,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      Text(Money.format(owed.owedMinor)),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EntryList extends StatelessWidget {
  const _EntryList({
    required this.entries,
    required this.onReceive,
    required this.onEdit,
    required this.onDelete,
  });

  final List<WorkEntry> entries;
  final ValueChanged<WorkEntry> onReceive;
  final ValueChanged<WorkEntry> onEdit;
  final ValueChanged<WorkEntry> onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (entries.isEmpty) {
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'No work recorded yet. Tap "Basic duty done" above, '
            'or add an extra job.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
      );
    }
    final children = <Widget>[];
    String? lastMonth;
    for (final entry in entries) {
      final month = entry.workDate.substring(0, 7);
      if (month != lastMonth) {
        lastMonth = month;
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Text(
              BudgetMonth.tryParse(month)!.label,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      }
      children.add(
        Card(
          child: ListTile(
            leading: Icon(
              entry.isDuty ? Icons.work_outline : Icons.handyman_outlined,
            ),
            title: Text(
              entry.isDuty
                  ? 'Duty'
                  : '${entry.displayTitle} · ${entry.personName ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              _subtitle(entry),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Work actions',
              onSelected: (action) {
                switch (action) {
                  case 'receive':
                    onReceive(entry);
                  case 'edit':
                    onEdit(entry);
                  case 'delete':
                    onDelete(entry);
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'receive', child: Text('Receive payment')),
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
            onTap: () => onEdit(entry),
          ),
        ),
      );
      children.add(const SizedBox(height: 8));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }

  String _subtitle(WorkEntry entry) {
    final date = AppDates.display(AppDates.fromDb(entry.workDate));
    final hours = entry.isDuty
        ? '${WorkMath.formatMinutes(entry.basicMinutes)} basic'
              '${entry.overtimeMinutes > 0 ? ' + ${WorkMath.formatMinutes(entry.overtimeMinutes)} overtime' : ''}'
        : entry.basicMinutes > 0
        ? WorkMath.formatMinutes(entry.basicMinutes)
        : '';
    final money = entry.promisedMinor == null
        ? entry.receivedMinor > 0
              ? 'Received ${Money.format(entry.receivedMinor)}'
              : 'Promised amount not entered'
        : 'Promised ${Money.format(entry.promisedMinor!)} · '
              'received ${Money.format(entry.receivedMinor)} · '
              '${entry.isFullyPaid ? 'fully paid' : 'owed ${Money.format(entry.owedMinor ?? 0)}'}';
    return [date, if (hours.isNotEmpty) hours, money].join(' · ');
  }
}
