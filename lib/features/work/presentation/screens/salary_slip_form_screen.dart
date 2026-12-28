import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../data/salary_slip_repository.dart';
import '../../domain/salary_slip.dart';
import '../../domain/work_job.dart';
import '../providers/salary_slip_provider.dart';
import '../providers/work_provider.dart';
import '../widgets/salary_slip_widgets.dart';

/// Add / edit a salary slip. Expected is the gross (before
/// deductions) and is prefilled from the job's monthly rate, the
/// month's promised work total, or the previous slip — always
/// labelled with its source, always editable, never invented.
/// Editing a received slip's amount/date/account updates its
/// linked income in the same save (see SalarySlipRepository).
class SalarySlipFormScreen extends ConsumerStatefulWidget {
  const SalarySlipFormScreen({super.key, this.slip});

  /// The slip being edited; null = add a new expected slip.
  final SalarySlip? slip;

  @override
  ConsumerState<SalarySlipFormScreen> createState() =>
      _SalarySlipFormScreenState();
}

class _DeductionRow {
  _DeductionRow({String name = '', String amount = ''})
    : nameController = TextEditingController(text: name),
      amountController = TextEditingController(text: amount);

  final TextEditingController nameController;
  final TextEditingController amountController;

  void dispose() {
    nameController.dispose();
    amountController.dispose();
  }
}

class _SalarySlipFormScreenState extends ConsumerState<SalarySlipFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late String _period;
  int? _jobId;
  bool _jobInitialized = false;
  late final TextEditingController _employerController;
  late final TextEditingController _expectedController;
  late final TextEditingController _actualController;
  late final TextEditingController _noteController;
  final List<_DeductionRow> _deductionRows = [];
  int? _accountId;
  DateTime? _receivedDate;
  bool _expectedTouched = false;
  bool _isSaving = false;
  String? _accountError;

  bool get _isEdit => widget.slip != null;
  bool get _isReceived => widget.slip?.isReceived ?? false;

  @override
  void initState() {
    super.initState();
    final slip = widget.slip;
    _period = slip?.period ?? AppDates.today().substring(0, 7);
    _jobId = slip?.jobId;
    _jobInitialized = _isEdit;
    _employerController = TextEditingController(text: slip?.employerName ?? '');
    _expectedController = TextEditingController(
      text: slip == null ? '' : Money.toPlainText(slip.expectedMinor),
    );
    _expectedTouched = _isEdit;
    _actualController = TextEditingController(
      text: slip?.actualReceivedMinor == null
          ? ''
          : Money.toPlainText(slip!.actualReceivedMinor!),
    );
    _noteController = TextEditingController(text: slip?.note ?? '');
    _accountId = slip?.accountId;
    _receivedDate = slip?.receivedOn == null
        ? null
        : AppDates.fromDb(slip!.receivedOn!);
    for (final deduction in slip?.deductions ?? const <SalaryDeduction>[]) {
      _deductionRows.add(
        _DeductionRow(
          name: deduction.name,
          amount: Money.toPlainText(deduction.amountMinor),
        ),
      );
    }
  }

  @override
  void dispose() {
    _employerController.dispose();
    _expectedController.dispose();
    _actualController.dispose();
    _noteController.dispose();
    for (final row in _deductionRows) {
      row.dispose();
    }
    super.dispose();
  }

  int get _deductionsTotalMinor => _deductionRows.fold(
    0,
    (sum, row) => sum + (Money.parseToMinor(row.amountController.text) ?? 0),
  );

  SalaryExpectedSuggestion? _suggestion(
    List<WorkJob> jobs,
    List<SalarySlip> slips,
  ) {
    final entries = ref.read(workEntriesProvider).value ?? const [];
    final job = jobs.where((j) => j.id == _jobId).firstOrNull;
    SalarySlip? previous;
    for (final slip in slips) {
      if (slip.id == widget.slip?.id) continue;
      if (slip.period.compareTo(_period) >= 0) continue;
      final sameOwner = _jobId != null
          ? slip.jobId == _jobId
          : slip.jobId == null &&
                slip.employerName.toLowerCase() ==
                    _employerController.text.trim().toLowerCase();
      if (!sameOwner) continue;
      if (previous == null || slip.period.compareTo(previous.period) > 0) {
        previous = slip;
      }
    }
    return suggestExpected(
      job: job,
      entries: entries,
      period: _period,
      previousExpectedMinor: previous?.expectedMinor,
    );
  }

  void _applySuggestion(List<WorkJob> jobs, List<SalarySlip> slips) {
    if (_expectedTouched) return;
    final suggestion = _suggestion(jobs, slips);
    final text = suggestion == null
        ? ''
        : Money.toPlainText(suggestion.amountMinor);
    if (_expectedController.text != text) {
      _expectedController.text = text;
    }
  }

  Future<void> _pickPeriod() async {
    final picked = await showDialog<String>(
      context: context,
      builder: (dialogContext) => _MonthPickerDialog(period: _period),
    );
    if (picked != null && picked != _period) {
      setState(() => _period = picked);
      _refreshSuggestion();
    }
  }

  void _movePeriod(int delta) {
    setState(() => _period = SalaryPeriod.shift(_period, delta));
    _refreshSuggestion();
  }

  void _refreshSuggestion() {
    final jobs = ref.read(workJobsProvider).value ?? const <WorkJob>[];
    final slips = ref.read(salarySlipsProvider).value ?? const <SalarySlip>[];
    setState(() => _applySuggestion(jobs, slips));
  }

  Future<void> _pickReceivedDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _receivedDate ?? now,
      firstDate: DateTime(2000),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Date received', 'পাওয়ার তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _receivedDate = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    final expectedMinor = Money.parseToMinor(_expectedController.text);
    if (expectedMinor == null) return;
    final deductions = <SalaryDeduction>[];
    for (final row in _deductionRows) {
      final name = row.nameController.text.trim();
      final amountText = row.amountController.text.trim();
      if (name.isEmpty && amountText.isEmpty) continue;
      final amount = Money.parseToMinor(amountText);
      if (name.isEmpty || amount == null || amount <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Every deduction needs a name and an amount above '
                    'zero, or remove that line.',
                'প্রতিটি কাটার নাম ও শূন্যের বেশি পরিমাণ লাগবে, '
                    'অথবা সেই লাইনটি সরিয়ে দিন।',
              ),
            ),
          ),
        );
        return;
      }
      deductions.add(SalaryDeduction(name: name, amountMinor: amount));
    }
    int? actualMinor;
    if (_isReceived) {
      actualMinor = Money.parseToMinor(_actualController.text);
      if (actualMinor == null || _receivedDate == null) return;
      if (widget.slip!.transactionId != null && _accountId == null) {
        setState(
          () => _accountError = context.tr(
            'This slip has a linked income entry, so an account is '
                'needed. Undo "received" on the slip to unlink it.',
            'এই স্লিপে লিংক করা আয় আছে, তাই অ্যাকাউন্ট লাগবে। '
                'লিংক খুলতে স্লিপে "পাওয়া গেছে" ফিরিয়ে নিন।',
          ),
        );
        return;
      }
    }
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(salarySlipRepositoryProvider);
      if (_isEdit) {
        await repository.updateSlip(
          id: widget.slip!.id,
          period: _period,
          jobId: _jobId,
          employerName: _employerController.text,
          expectedMinor: expectedMinor,
          deductions: deductions,
          note: _noteController.text,
          actualReceivedMinor: actualMinor,
          receivedOn: _receivedDate == null
              ? null
              : AppDates.toDb(_receivedDate!),
          accountId: _accountId,
        );
      } else {
        await repository.addSlip(
          period: _period,
          jobId: _jobId,
          employerName: _employerController.text,
          expectedMinor: expectedMinor,
          deductions: deductions,
          plannedAccountId: _accountId,
          note: _noteController.text,
        );
      }
      if (!mounted) return;
      refreshSalarySlipsData(ref);
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidSalarySlipException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the slip'),
              'স্লিপ সেভ করা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final jobs = ref.watch(workJobsProvider);
    final slips = ref.watch(salarySlipsProvider);
    // Entries feed the expected-amount suggestion.
    ref.watch(workEntriesProvider);
    final accounts = ref.watch(accountsProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEdit
              ? context.tr('Edit salary slip', 'বেতনের স্লিপ বদলান')
              : context.tr('Add salary slip', 'বেতনের স্লিপ যোগ করুন'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: [
            Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Period: the month the salary is FOR.
                    Row(
                      children: [
                        IconButton(
                          tooltip: context.tr('Previous month', 'আগের মাস'),
                          icon: const Icon(Icons.chevron_left),
                          onPressed: _isSaving ? null : () => _movePeriod(-1),
                        ),
                        Expanded(
                          child: InkWell(
                            onTap: _isSaving ? null : _pickPeriod,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: Column(
                                children: [
                                  Text(
                                    salaryPeriodText(context, _period),
                                    style: theme.textTheme.titleLarge,
                                    textAlign: TextAlign.center,
                                  ),
                                  Text(
                                    context.tr(
                                      'Month this salary is for',
                                      'যে মাসের বেতন',
                                    ),
                                    style: theme.textTheme.bodySmall,
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: context.tr('Next month', 'পরের মাস'),
                          icon: const Icon(Icons.chevron_right),
                          onPressed: _isSaving ? null : () => _movePeriod(1),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    jobs.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) => Text(
                        context.tr(
                          ErrorText.friendly(error, action: 'load your jobs'),
                          'চাকরি লোড করা যায়নি।',
                        ),
                      ),
                      data: (jobList) {
                        if (!_jobInitialized) {
                          _jobInitialized = true;
                          final active = jobList
                              .where((j) => j.isActive)
                              .firstOrNull;
                          if (active != null) {
                            _jobId = active.id;
                            if (_employerController.text.trim().isEmpty) {
                              _employerController.text = active.company;
                            }
                          }
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted) _refreshSuggestion();
                          });
                        }
                        return DropdownButtonFormField<int?>(
                          key: ValueKey('salary-job-$_jobId'),
                          initialValue: _jobId,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: context.tr(
                              'Job (optional)',
                              'চাকরি (ঐচ্ছিক)',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(
                                context.tr(
                                  'No job profile',
                                  'চাকরির প্রোফাইল নেই',
                                ),
                              ),
                            ),
                            for (final job in jobList)
                              DropdownMenuItem<int?>(
                                value: job.id,
                                child: Text(
                                  job.isActive
                                      ? job.company
                                      : '${job.company} (${context.tr('archived', 'আর্কাইভ করা')})',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _isSaving
                              ? null
                              : (value) {
                                  final previous = jobList
                                      .where((j) => j.id == _jobId)
                                      .firstOrNull;
                                  setState(() => _jobId = value);
                                  final job = jobList
                                      .where((j) => j.id == value)
                                      .firstOrNull;
                                  if (job != null &&
                                      (_employerController.text
                                              .trim()
                                              .isEmpty ||
                                          _employerController.text.trim() ==
                                              previous?.company)) {
                                    _employerController.text = job.company;
                                  }
                                  _refreshSuggestion();
                                },
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _employerController,
                      enabled: !_isSaving,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Employer name',
                          'নিয়োগকর্তার নাম',
                        ),
                        border: const OutlineInputBorder(),
                      ),
                      validator: (value) =>
                          (value == null || value.trim().isEmpty)
                          ? context.tr(
                              'Enter the employer name',
                              'নিয়োগকর্তার নাম লিখুন',
                            )
                          : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _expectedController,
                      enabled: !_isSaving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                      ],
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Expected amount (before deductions)',
                          'প্রত্যাশিত পরিমাণ (কাটার আগে)',
                        ),
                        prefixText: 'QAR ',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() => _expectedTouched = true),
                      validator: (value) {
                        final error = Money.validateAmountText(
                          value,
                          allowZero: true,
                        );
                        if (error == null) return null;
                        return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                      },
                    ),
                    slips.when(
                      loading: () => const SizedBox.shrink(),
                      error: (_, _) => const SizedBox.shrink(),
                      data: (slipList) {
                        final jobList = jobs.value ?? const <WorkJob>[];
                        final suggestion = _suggestion(jobList, slipList);
                        if (suggestion == null) {
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              context.tr(
                                'No rate or work total found for this '
                                    'month — type the expected amount.',
                                'এই মাসের রেট বা কাজের হিসাব পাওয়া '
                                    'যায়নি — প্রত্যাশিত পরিমাণ লিখুন।',
                              ),
                              style: theme.textTheme.bodySmall,
                            ),
                          );
                        }
                        final source = switch (suggestion.source) {
                          SalaryExpectedSource.monthlyRate => context.tr(
                            'monthly rate from the job profile',
                            'চাকরির প্রোফাইলের মাসিক রেট',
                          ),
                          SalaryExpectedSource.workPromised => context.tr(
                            'promised total of ${suggestion.dutyDays} '
                                'duty days this month'
                                '${suggestion.overtimeMinutes > 0 ? ' + ${(suggestion.overtimeMinutes / 60).toStringAsFixed(1)} overtime hours' : ''}',
                            'এই মাসের ${suggestion.dutyDays} দিনের '
                                'ডিউটির প্রতিশ্রুত মোট'
                                '${suggestion.overtimeMinutes > 0 ? ' + ${(suggestion.overtimeMinutes / 60).toStringAsFixed(1)} ঘণ্টা ওভারটাইম' : ''}',
                          ),
                          SalaryExpectedSource.previousSlip => context.tr(
                            'previous slip\'s expected amount',
                            'আগের স্লিপের প্রত্যাশিত পরিমাণ',
                          ),
                        };
                        return Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  context.tr(
                                    'Suggested ${Money.format(suggestion.amountMinor)} — $source.',
                                    'প্রস্তাবিত ${Money.format(suggestion.amountMinor)} — $source।',
                                  ),
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                              TextButton(
                                onPressed: _isSaving
                                    ? null
                                    : () => setState(() {
                                        _expectedTouched = true;
                                        _expectedController.text =
                                            Money.toPlainText(
                                              suggestion.amountMinor,
                                            );
                                      }),
                                child: Text(context.tr('Use', 'নিন')),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 24),
                    Text(
                      context.tr('Deductions', 'কাটা টাকা'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      context.tr(
                        'Food, accommodation, advance — each line the '
                            'employer cut. The total is calculated.',
                        'খাবার, থাকা, অগ্রিম — নিয়োগকর্তা যা যা কেটেছে। '
                            'মোট হিসাব করা হবে।',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < _deductionRows.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextFormField(
                                controller: _deductionRows[i].nameController,
                                enabled: !_isSaving,
                                textCapitalization: TextCapitalization.words,
                                decoration: InputDecoration(
                                  labelText: context.tr('Name', 'নাম'),
                                  border: const OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: TextFormField(
                                controller: _deductionRows[i].amountController,
                                enabled: !_isSaving,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(
                                    RegExp(r'[0-9.,]'),
                                  ),
                                ],
                                decoration: InputDecoration(
                                  labelText: context.tr('Amount', 'পরিমাণ'),
                                  prefixText: 'QAR ',
                                  border: const OutlineInputBorder(),
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                            IconButton(
                              tooltip: context.tr(
                                'Remove deduction',
                                'কাটা সরান',
                              ),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: _isSaving
                                  ? null
                                  : () => setState(() {
                                      _deductionRows.removeAt(i).dispose();
                                    }),
                            ),
                          ],
                        ),
                      ),
                    OutlinedButton.icon(
                      onPressed: _isSaving
                          ? null
                          : () => setState(
                              () => _deductionRows.add(_DeductionRow()),
                            ),
                      icon: const Icon(Icons.add),
                      label: Text(context.tr('Add deduction', 'কাটা যোগ করুন')),
                    ),
                    const SizedBox(height: 12),
                    Builder(
                      builder: (context) {
                        final expected =
                            Money.parseToMinor(_expectedController.text) ?? 0;
                        final net = expected - _deductionsTotalMinor;
                        return Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              children: [
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Expected (gross)',
                                    'প্রত্যাশিত (মোট)',
                                  ),
                                  value: Money.format(expected),
                                ),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Total deductions',
                                    'মোট কাটা',
                                  ),
                                  value:
                                      '−${Money.format(_deductionsTotalMinor)}',
                                ),
                                const Divider(),
                                SalarySummaryRow(
                                  label: context.tr(
                                    'Net expected (should arrive)',
                                    'নেট প্রত্যাশিত (আসার কথা)',
                                  ),
                                  value: Money.format(net),
                                  bold: true,
                                  valueColor: net < 0
                                      ? theme.colorScheme.error
                                      : null,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                    if (_isReceived) ...[
                      const SizedBox(height: 24),
                      Text(
                        context.tr('Received', 'পাওয়া গেছে'),
                        style: theme.textTheme.titleMedium,
                      ),
                      if (widget.slip!.transactionId != null)
                        Text(
                          context.tr(
                            'This slip has a linked income entry. '
                                'Changing the amount, date or account '
                                'here updates that entry in the same '
                                'save, so balances stay correct.',
                            'এই স্লিপে লিংক করা আয় আছে। এখানে পরিমাণ, '
                                'তারিখ বা অ্যাকাউন্ট বদলালে সেই এন্ট্রিও '
                                'একই সেভে বদলে যাবে, ব্যালেন্স ঠিক থাকবে।',
                          ),
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        Text(
                          context.tr(
                            'Marked as already recorded elsewhere — no '
                                'income entry is linked to this slip.',
                            'অন্য জায়গায় রেকর্ড করা হিসেবে চিহ্নিত — '
                                'এই স্লিপে কোনো আয় লিংক করা নেই।',
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _actualController,
                        enabled: !_isSaving,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                        ],
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Amount actually received',
                            'আসলে পাওয়া পরিমাণ',
                          ),
                          prefixText: 'QAR ',
                          border: const OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final error = Money.validateAmountText(
                            value,
                            allowZero: true,
                          );
                          if (error == null) return null;
                          return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                        },
                      ),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.calendar_month_outlined),
                        title: Text(
                          context.tr('Date received', 'পাওয়ার তারিখ'),
                        ),
                        subtitle: Text(
                          _receivedDate == null
                              ? '—'
                              : salaryDateText(
                                  context,
                                  AppDates.toDb(_receivedDate!),
                                ),
                        ),
                        trailing: const Icon(Icons.edit_outlined),
                        onTap: _isSaving ? null : _pickReceivedDate,
                      ),
                    ],
                    const SizedBox(height: 16),
                    accounts.when(
                      loading: () => const LinearProgressIndicator(),
                      error: (error, _) => Text(
                        context.tr(
                          ErrorText.friendly(
                            error,
                            action: 'load your accounts',
                          ),
                          'অ্যাকাউন্ট লোড করা যায়নি।',
                        ),
                      ),
                      data: (accountList) {
                        final qar = [
                          for (final item in accountList)
                            if (item.account.currencyCode ==
                                SalarySlipRepository.currencyCode)
                              item,
                        ];
                        final selectedKnown =
                            _accountId == null ||
                            qar.any((a) => a.account.id == _accountId);
                        return DropdownButtonFormField<int?>(
                          key: ValueKey('salary-account-$_accountId'),
                          initialValue: selectedKnown ? _accountId : null,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: _isReceived
                                ? context.tr(
                                    'Money went into (QAR account)',
                                    'টাকা গেছে (QAR অ্যাকাউন্ট)',
                                  )
                                : context.tr(
                                    'Expected into (QAR account, optional)',
                                    'যে অ্যাকাউন্টে আসবে (QAR, ঐচ্ছিক)',
                                  ),
                            border: const OutlineInputBorder(),
                            errorText: _accountError,
                          ),
                          items: [
                            DropdownMenuItem<int?>(
                              value: null,
                              child: Text(
                                context.tr(
                                  'No account / cash',
                                  'অ্যাকাউন্ট নেই / নগদ',
                                ),
                              ),
                            ),
                            for (final item in qar)
                              DropdownMenuItem<int?>(
                                value: item.account.id,
                                child: Text(
                                  item.account.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: _isSaving
                              ? null
                              : (value) => setState(() {
                                  _accountId = value;
                                  _accountError = null;
                                }),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _noteController,
                      enabled: !_isSaving,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Note (optional)',
                          'নোট (ঐচ্ছিক)',
                        ),
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 24),
                    FilledButton.icon(
                      onPressed: _isSaving ? null : _save,
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: Text(
                        _isEdit
                            ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                            : context.tr('Save slip', 'স্লিপ সেভ করুন'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Year chevrons + month grid, returns 'YYYY-MM'.
class _MonthPickerDialog extends StatefulWidget {
  const _MonthPickerDialog({required this.period});

  final String period;

  @override
  State<_MonthPickerDialog> createState() => _MonthPickerDialogState();
}

class _MonthPickerDialogState extends State<_MonthPickerDialog> {
  late int _year = int.parse(widget.period.substring(0, 4));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.chevron_left),
            onPressed: _year > 2000 ? () => setState(() => _year--) : null,
          ),
          Expanded(child: Text('$_year', textAlign: TextAlign.center)),
          IconButton(
            icon: const Icon(Icons.chevron_right),
            onPressed: _year < 2100 ? () => setState(() => _year++) : null,
          ),
        ],
      ),
      content: SizedBox(
        width: 320,
        child: GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          childAspectRatio: 2.2,
          children: [
            for (var month = 1; month <= 12; month++)
              Padding(
                padding: const EdgeInsets.all(4),
                child: OutlinedButton(
                  onPressed: () =>
                      Navigator.pop(context, SalaryPeriod.of(_year, month)),
                  child: Text(
                    SalaryPeriod.monthName(
                      month,
                      bangla: context.isBangla,
                    ).substring(0, context.isBangla ? 4 : 3),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(context.tr('Cancel', 'বাতিল')),
        ),
      ],
    );
  }
}
