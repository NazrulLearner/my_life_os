import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../domain/work_entry.dart';
import '../../domain/work_job.dart';
import '../providers/work_provider.dart';
import '../widgets/receipt_dialog.dart';

/// Add / edit a duty day or an extra job. When editing, the payments
/// received for the entry are listed below and can be added, edited
/// or deleted; each payment can post income into an account.
class WorkEntryFormScreen extends ConsumerStatefulWidget {
  const WorkEntryFormScreen({super.key, this.entry, this.initialKind});

  final WorkEntry? entry;
  final WorkKind? initialKind;

  @override
  ConsumerState<WorkEntryFormScreen> createState() =>
      _WorkEntryFormScreenState();
}

class _WorkEntryFormScreenState extends ConsumerState<WorkEntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late WorkKind _kind;
  late DateTime _date;
  late int _basicMinutes;
  late int _overtimeMinutes;
  late final TextEditingController _person;
  late final TextEditingController _title;
  late final TextEditingController _promised;
  late final TextEditingController _receivedNow;
  late final TextEditingController _note;
  int? _receivedAccountId;
  int? _jobId;
  bool _jobDefaultApplied = false;
  // True once the promised amount was typed by hand (or was already
  // on the entry being edited): auto-fill must never overwrite it.
  bool _promisedManual = false;
  bool _settingAuto = false;
  bool _saving = false;

  bool get _isEditing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _kind = entry?.kind ?? widget.initialKind ?? WorkKind.extra;
    _date = entry != null ? AppDates.fromDb(entry.workDate) : DateTime.now();
    _basicMinutes =
        entry?.basicMinutes ??
        (_kind == WorkKind.duty ? WorkMath.basicDutyMinutes : 0);
    _overtimeMinutes = entry?.overtimeMinutes ?? 0;
    _person = TextEditingController(text: entry?.personName ?? '');
    _title = TextEditingController(text: entry?.title ?? '');
    _promised = TextEditingController(
      text: entry?.promisedMinor != null
          ? Money.toPlainText(entry!.promisedMinor!)
          : '',
    );
    _receivedNow = TextEditingController();
    _note = TextEditingController(text: entry?.note ?? '');
    _jobId = entry?.jobId;
    _jobDefaultApplied = entry != null;
    _promisedManual = entry?.promisedMinor != null;
    _promised.addListener(() {
      if (!_settingAuto) _promisedManual = true;
    });
  }

  @override
  void dispose() {
    _person.dispose();
    _title.dispose();
    _promised.dispose();
    _receivedNow.dispose();
    _note.dispose();
    super.dispose();
  }

  int? get _promisedMinor {
    final text = _promised.text.trim();
    return text.isEmpty ? null : Money.parseToMinor(text);
  }

  WorkJob? _jobById(List<WorkJob> jobs, int? id) {
    for (final job in jobs) {
      if (job.id == id) return job;
    }
    return null;
  }

  /// Prefills the promised amount from the job rate (duty only).
  /// Never touches an amount typed by hand.
  void _applyAutoPromised(List<WorkJob> jobs) {
    if (_promisedManual || _kind != WorkKind.duty) return;
    final job = _jobById(jobs, _jobId);
    final suggested = job == null
        ? null
        : WorkJobMath.suggestedPromisedMinor(
            job,
            basicMinutes: _basicMinutes,
            overtimeMinutes: _overtimeMinutes,
          );
    _settingAuto = true;
    _promised.text = suggested == null ? '' : Money.toPlainText(suggested);
    _settingAuto = false;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final repository = ref.read(workRepositoryProvider);
      final entry = widget.entry;
      if (entry == null) {
        await repository.addEntry(
          kind: _kind,
          workDate: AppDates.toDb(_date),
          basicMinutes: _basicMinutes,
          overtimeMinutes: _kind == WorkKind.duty ? _overtimeMinutes : 0,
          title: _kind == WorkKind.extra ? _title.text : null,
          personName: _person.text,
          promisedMinor: _promisedMinor,
          note: _note.text,
          jobId: _jobId,
          receivedNowMinor: _receivedNow.text.trim().isEmpty
              ? 0
              : Money.parseToMinor(_receivedNow.text)!,
          receivedOn: AppDates.today(),
          receivedAccountId: _receivedAccountId,
        );
      } else {
        await repository.updateEntry(
          id: entry.id,
          workDate: AppDates.toDb(_date),
          basicMinutes: _basicMinutes,
          overtimeMinutes: entry.isDuty ? _overtimeMinutes : 0,
          title: entry.isDuty ? null : _title.text,
          personName: _person.text,
          promisedMinor: _promisedMinor,
          note: _note.text,
          jobId: _jobId,
        );
      }
      refreshWorkData(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'save the work')),
        ),
      );
    }
  }

  Future<void> _deleteEntry() async {
    final entry = widget.entry!;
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
    if (confirmed != true) return;
    try {
      await ref.read(workRepositoryProvider).deleteEntry(entry.id);
      refreshWorkData(ref);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ErrorText.friendly(error, action: 'delete the work entry'),
          ),
        ),
      );
    }
  }

  String _promisedHelper(AsyncValue<List<WorkJob>> jobs) {
    final job = jobs.maybeWhen(
      data: (list) => _jobById(list, _jobId),
      orElse: () => null,
    );
    if (job != null &&
        job.payType == WorkPayType.monthly &&
        job.rateMinor != null) {
      return 'Monthly pay ${Money.format(job.rateMinor!)} — '
          'no per-day amount is auto-filled.';
    }
    if (job != null && !_promisedManual && _kind == WorkKind.duty) {
      return 'Auto-filled from the job rate. You can change it.';
    }
    return 'Leave empty if the amount is not known yet.';
  }

  Widget _stepper({
    required String label,
    required int minutes,
    required ValueChanged<int> onChanged,
    int step = 30,
    int max = 1440,
  }) {
    return Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(
          tooltip: 'Less',
          onPressed: minutes <= 0
              ? null
              : () => onChanged((minutes - step).clamp(0, max)),
          icon: const Icon(Icons.remove_circle_outline),
        ),
        SizedBox(
          width: 64,
          child: Text(
            WorkMath.formatMinutes(minutes),
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          tooltip: 'More',
          onPressed: minutes >= max
              ? null
              : () => onChanged((minutes + step).clamp(0, max)),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final isDuty = _kind == WorkKind.duty;
    final accounts = ref.watch(accountsProvider);
    final people = ref.watch(pastWorkPeopleProvider);
    final jobs = ref.watch(workJobsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? 'Edit ${isDuty ? 'duty' : 'extra work'}'
              : 'Add ${isDuty ? 'duty' : 'extra work'}',
        ),
        actions: [
          if (_isEditing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _saving ? null : _deleteEntry,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!_isEditing)
                      SegmentedButton<WorkKind>(
                        segments: const [
                          ButtonSegment(
                            value: WorkKind.duty,
                            icon: Icon(Icons.work_outline),
                            label: Text('Duty'),
                          ),
                          ButtonSegment(
                            value: WorkKind.extra,
                            icon: Icon(Icons.handyman_outlined),
                            label: Text('Extra work'),
                          ),
                        ],
                        selected: {_kind},
                        onSelectionChanged: (selection) {
                          setState(() {
                            _kind = selection.first;
                            if (_kind == WorkKind.duty && _basicMinutes == 0) {
                              _basicMinutes = WorkMath.basicDutyMinutes;
                            }
                          });
                        },
                      ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.calendar_today_outlined),
                      title: const Text('Date'),
                      subtitle: Text(
                        '${AppDates.display(_date)}'
                        '${_date.weekday == DateTime.friday ? ' · Friday (holiday)' : ''}',
                      ),
                      trailing: const Icon(Icons.edit_outlined),
                      onTap: () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: _date,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => _date = picked);
                      },
                    ),

                    jobs.maybeWhen(
                      data: (list) {
                        // New duty defaults to the most recent active
                        // job (list is active-first, newest first).
                        if (!_jobDefaultApplied) {
                          _jobDefaultApplied = true;
                          if (_kind == WorkKind.duty) {
                            final active = list
                                .where((j) => j.isActive)
                                .toList();
                            if (active.isNotEmpty) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (!mounted) return;
                                setState(() => _jobId = active.first.id);
                                _applyAutoPromised(list);
                              });
                            }
                          }
                        }
                        final selectable = list
                            .where((j) => j.isActive || j.id == _jobId)
                            .toList();
                        if (selectable.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: DropdownButtonFormField<int?>(
                            isExpanded: true,
                            initialValue: _jobId,
                            decoration: const InputDecoration(
                              labelText: 'Job / company (optional)',
                              prefixIcon: Icon(Icons.business_outlined),
                            ),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('No job'),
                              ),
                              for (final job in selectable)
                                DropdownMenuItem<int?>(
                                  value: job.id,
                                  child: Text(
                                    job.isActive
                                        ? job.company
                                        : '${job.company} (archived)',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                            ],
                            onChanged: (value) {
                              setState(() => _jobId = value);
                              _applyAutoPromised(list);
                            },
                          ),
                        );
                      },
                      orElse: () => const SizedBox.shrink(),
                    ),
                    if (!isDuty) ...[
                      const SizedBox(height: 8),
                      TextFormField(
                        controller: _person,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Work for (person)',
                          hintText: 'Who will pay you?',
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter who the work was for'
                            : null,
                      ),
                      people.maybeWhen(
                        data: (names) => names.isEmpty
                            ? const SizedBox.shrink()
                            : Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Wrap(
                                  spacing: 8,
                                  children: [
                                    for (final name in names.take(6))
                                      ActionChip(
                                        label: Text(name),
                                        onPressed: () =>
                                            setState(() => _person.text = name),
                                      ),
                                  ],
                                ),
                              ),
                        orElse: () => const SizedBox.shrink(),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _title,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          labelText: 'What work',
                          hintText: 'For example: plumbing, sewing',
                        ),
                        validator: (value) => (value ?? '').trim().isEmpty
                            ? 'Enter what the work was'
                            : null,
                      ),
                    ],
                    const SizedBox(height: 8),
                    _stepper(
                      label: isDuty ? 'Basic hours' : 'Hours worked',
                      minutes: _basicMinutes,
                      onChanged: (value) {
                        setState(() => _basicMinutes = value);
                        jobs.maybeWhen(data: _applyAutoPromised, orElse: () {});
                      },
                    ),
                    if (isDuty)
                      _stepper(
                        label: 'Overtime',
                        minutes: _overtimeMinutes,
                        onChanged: (value) {
                          setState(() => _overtimeMinutes = value);
                          jobs.maybeWhen(
                            data: _applyAutoPromised,
                            orElse: () {},
                          );
                        },
                      ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _promised,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'Promised amount (QAR, optional)',
                        prefixText: 'QAR ',
                        helperText: _promisedHelper(jobs),
                      ),
                      validator: (value) => Money.validateAmountText(
                        value,
                        allowEmpty: true,
                        allowZero: true,
                      ),
                    ),
                    if (!_isEditing) ...[
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _receivedNow,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Received now (QAR, optional)',
                          prefixText: 'QAR ',
                        ),
                        validator: (value) =>
                            Money.validateAmountText(value, allowEmpty: true),
                      ),
                      const SizedBox(height: 12),
                      accounts.when(
                        loading: () => const LinearProgressIndicator(),
                        error: (error, _) => Text(
                          ErrorText.friendly(error, action: 'load accounts'),
                        ),
                        data: (list) => DropdownButtonFormField<int?>(
                          isExpanded: true,
                          initialValue: _receivedAccountId,
                          decoration: const InputDecoration(
                            labelText: 'Add received money to account',
                          ),
                          items: [
                            const DropdownMenuItem<int?>(
                              value: null,
                              child: Text('No account (record only)'),
                            ),
                            for (final item in list)
                              DropdownMenuItem<int?>(
                                value: item.account.id,
                                child: Text(
                                  item.account.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (value) =>
                              setState(() => _receivedAccountId = value),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _note,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Note (optional)',
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _saving ? null : _save,
                        child: Text(_saving ? 'Saving…' : 'Save'),
                      ),
                    ),
                    if (entry != null) ...[
                      const SizedBox(height: 24),
                      _ReceiptsSection(entry: entry),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Payments received for this entry, with add / edit / delete.
class _ReceiptsSection extends ConsumerWidget {
  const _ReceiptsSection({required this.entry});

  final WorkEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final receipts = ref.watch(workReceiptsProvider(entry.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Payments received',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => showReceiptDialog(context, ref, entry: entry),
              icon: const Icon(Icons.add),
              label: const Text('Receive'),
            ),
          ],
        ),
        receipts.when(
          loading: () => const LinearProgressIndicator(),
          error: (error, _) =>
              Text(ErrorText.friendly(error, action: 'load payments')),
          data: (list) {
            if (list.isEmpty) {
              return const Text('No payments received yet.');
            }
            return Column(
              children: [
                for (final receipt in list)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.payments_outlined),
                      title: Text(Money.format(receipt.amountMinor)),
                      subtitle: Text(
                        '${AppDates.display(AppDates.fromDb(receipt.receivedOn))}'
                        '${receipt.accountName != null ? ' · ${receipt.accountName}' : ' · no account'}'
                        '${receipt.note != null ? ' · ${receipt.note}' : ''}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: PopupMenuButton<String>(
                        tooltip: 'Payment actions',
                        onSelected: (action) async {
                          if (action == 'edit') {
                            await showReceiptDialog(
                              context,
                              ref,
                              entry: entry,
                              receipt: receipt,
                            );
                          } else if (action == 'delete') {
                            final confirmed = await showDialog<bool>(
                              context: context,
                              builder: (context) => AlertDialog(
                                title: const Text('Delete this payment?'),
                                content: Text(
                                  receipt.transactionId != null
                                      ? 'The income recorded in '
                                            '${receipt.accountName ?? 'the account'} '
                                            'is deleted too, so the balance goes '
                                            'back. This cannot be undone.'
                                      : 'This cannot be undone.',
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () =>
                                        Navigator.of(context).pop(false),
                                    child: const Text('Cancel'),
                                  ),
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: Theme.of(context)
                                          .colorScheme
                                          .error,
                                    ),
                                    onPressed: () =>
                                        Navigator.of(context).pop(true),
                                    child: const Text('Delete'),
                                  ),
                                ],
                              ),
                            );
                            if (confirmed == true && context.mounted) {
                              try {
                                await ref
                                    .read(workRepositoryProvider)
                                    .deleteReceipt(receipt.id);
                                refreshWorkData(ref);
                              } catch (error) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        ErrorText.friendly(
                                          error,
                                          action: 'delete the payment',
                                        ),
                                      ),
                                    ),
                                  );
                                }
                              }
                            }
                          }
                        },
                        itemBuilder: (context) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
