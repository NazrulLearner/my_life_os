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
import '../providers/salary_slip_provider.dart';
import 'salary_slip_widgets.dart';

/// Opens Mark received for one expected slip and returns true when
/// saved. This is where double income is prevented: the user
/// explicitly chooses to link an existing income entry, record
/// that the money is already counted elsewhere, or add the income
/// because it is not recorded yet. The safest choice for what the
/// app already knows is pre-selected.
Future<bool> showMarkSalaryReceivedSheet(
  BuildContext context,
  SalarySlip slip,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => MarkSalaryReceivedSheet(slip: slip),
  );
  return saved == true;
}

class MarkSalaryReceivedSheet extends ConsumerStatefulWidget {
  const MarkSalaryReceivedSheet({super.key, required this.slip});

  final SalarySlip slip;

  @override
  ConsumerState<MarkSalaryReceivedSheet> createState() =>
      _MarkSalaryReceivedSheetState();
}

class _MarkSalaryReceivedSheetState
    extends ConsumerState<MarkSalaryReceivedSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _isSaving = false;
  String? _accountError;

  SalaryReceiveContext? _receiveContext;
  bool _contextFailed = false;
  SalaryIncomeChoice _choice = SalaryIncomeChoice.alreadyRecorded;
  bool _userChose = false;
  int? _candidateId;

  SalarySlip get _slip => widget.slip;

  int get _targetMinor =>
      Money.parseToMinor(_amountController.text) ?? _slip.netExpectedMinor;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: Money.toPlainText(
        _slip.netExpectedMinor < 0 ? 0 : _slip.netExpectedMinor,
      ),
    );
    _accountId = _slip.accountId;
    _loadContext();
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _loadContext() async {
    try {
      final contextData = await ref
          .read(salarySlipRepositoryProvider)
          .getReceiveContext(_slip);
      if (!mounted) return;
      setState(() {
        _receiveContext = contextData;
        _applyRecommendation();
      });
    } catch (_) {
      if (!mounted) return;
      // Without the context we cannot prove the salary is not
      // recorded yet, so default to posting nothing.
      setState(() {
        _contextFailed = true;
        _choice = SalaryIncomeChoice.alreadyRecorded;
      });
    }
  }

  void _applyRecommendation() {
    final contextData = _receiveContext;
    if (contextData == null || _userChose) return;
    _choice = SalaryLinkChoice.recommend(
      candidates: contextData.candidates,
      targetMinor: _targetMinor,
      alreadyRecorded: contextData.alreadyRecorded,
    );
    if (_choice == SalaryIncomeChoice.linkExisting) {
      final ranked = SalaryLinkChoice.ranked(
        contextData.candidates,
        _targetMinor,
      );
      _candidateId = ranked.isEmpty ? null : ranked.first.transactionId;
    }
  }

  void _pickCandidate(SalaryIncomeCandidate candidate) {
    setState(() {
      _userChose = true;
      _choice = SalaryIncomeChoice.linkExisting;
      _candidateId = candidate.transactionId;
      // Show exactly what the slip will record: the entry's own
      // amount, date and account.
      _amountController.text = Money.toPlainText(candidate.amountMinor);
      _date = AppDates.fromDb(candidate.occurredOn);
      _accountId = candidate.accountId;
      _accountError = null;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      // Received means the money already arrived: no future dates.
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Date received', 'পাওয়ার তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Double-tap guard; the repository also refuses a second
    // "received" and a second link to the same income.
    if (_isSaving) return;
    if (_choice != SalaryIncomeChoice.linkExisting &&
        !_formKey.currentState!.validate()) {
      return;
    }
    final amountMinor = Money.parseToMinor(_amountController.text);
    if (_choice == SalaryIncomeChoice.createNew) {
      if (amountMinor == null || amountMinor <= 0) return;
      if (_accountId == null) {
        setState(
          () => _accountError = context.tr(
            'Please choose an account',
            'একটি অ্যাকাউন্ট বেছে নিন',
          ),
        );
        return;
      }
    }
    if (_choice == SalaryIncomeChoice.linkExisting && _candidateId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Choose the income entry to link, or pick another option.',
              'লিংক করার আয়ের এন্ট্রি বেছে নিন, অথবা অন্য অপশন নিন।',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      await ref
          .read(salarySlipRepositoryProvider)
          .markReceived(
            slipId: _slip.id,
            choice: _choice,
            actualMinor: amountMinor,
            receivedOn: AppDates.toDb(_date),
            accountId: _accountId,
            linkTransactionId: _candidateId,
          );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidSalarySlipException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the salary'),
              'বেতন সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final accounts = ref.watch(accountsProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final contextData = _receiveContext;
    final ranked = contextData == null
        ? const <SalaryIncomeCandidate>[]
        : SalaryLinkChoice.ranked(contextData.candidates, _targetMinor);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + bottomInset),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  context.tr(
                    'Salary received: ${salaryPeriodText(context, _slip.period)}',
                    'বেতন পাওয়া গেছে: ${salaryPeriodText(context, _slip.period)}',
                  ),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    '${_slip.employerName} · Expected '
                        '${Money.format(_slip.expectedMinor)}'
                        '${_slip.deductionsTotalMinor > 0 ? ' − deductions ${Money.format(_slip.deductionsTotalMinor)} = net ${Money.format(_slip.netExpectedMinor)}' : ''}',
                    '${_slip.employerName} · প্রত্যাশিত '
                        '${Money.format(_slip.expectedMinor)}'
                        '${_slip.deductionsTotalMinor > 0 ? ' − কাটা ${Money.format(_slip.deductionsTotalMinor)} = নেট ${Money.format(_slip.netExpectedMinor)}' : ''}',
                  ),
                  style: theme.textTheme.bodyMedium,
                ),
                if (contextData != null &&
                    contextData.alreadyRecorded.hasAny) ...[
                  const SizedBox(height: 12),
                  _AlreadyRecordedWarning(info: contextData.alreadyRecorded),
                ],
                if (_contextFailed) ...[
                  const SizedBox(height: 12),
                  Text(
                    context.tr(
                      'Could not check for income already recorded. '
                          'Choose carefully below so the salary is not '
                          'counted twice.',
                      'আগে থেকে রেকর্ড করা আয় আছে কিনা যাচাই করা যায়নি। '
                          'বেতন যেন দুইবার না গোনা হয়, নিচে সাবধানে বেছে নিন।',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                TextFormField(
                  controller: _amountController,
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
                    helperText: context.tr(
                      'Starts at the net expected. Change it to what '
                          'really arrived.',
                      'নেট প্রত্যাশিত দিয়ে শুরু। আসলে যা এসেছে তা লিখুন।',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setState(_applyRecommendation),
                  validator: (value) {
                    final error = Money.validateAmountText(
                      value,
                      allowZero: true,
                    );
                    if (error == null) return null;
                    return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                  },
                ),
                const SizedBox(height: 16),
                accounts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text(
                    context.tr(
                      ErrorText.friendly(error, action: 'load your accounts'),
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
                    if (_accountId != null &&
                        !qar.any((a) => a.account.id == _accountId) &&
                        _choice != SalaryIncomeChoice.linkExisting) {
                      _accountId = qar.isEmpty ? null : qar.first.account.id;
                    }
                    // A linked entry may sit in an archived account:
                    // keep it selectable so the value always matches
                    // an item.
                    final linkedCandidate = ranked
                        .where((c) => c.transactionId == _candidateId)
                        .firstOrNull;
                    final extraAccount =
                        _choice == SalaryIncomeChoice.linkExisting &&
                            _accountId != null &&
                            !qar.any((a) => a.account.id == _accountId)
                        ? linkedCandidate
                        : null;
                    return DropdownButtonFormField<int?>(
                      key: ValueKey('salary-received-account-$_accountId'),
                      initialValue: _accountId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Money went into (QAR account)',
                          'টাকা গেছে (QAR অ্যাকাউন্ট)',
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
                        if (extraAccount != null)
                          DropdownMenuItem<int?>(
                            value: extraAccount.accountId,
                            child: Text(
                              extraAccount.accountName,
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
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(context.tr('Date received', 'পাওয়ার তারিখ')),
                  subtitle: Text(salaryDateText(context, AppDates.toDb(_date))),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _isSaving ? null : _pickDate,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'How is this salary recorded?',
                    'এই বেতন কীভাবে রেকর্ড করা আছে?',
                  ),
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr(
                    'Choose one, so the same salary is never counted '
                        'twice.',
                    'একটি বেছে নিন, যাতে একই বেতন দুইবার না গোনা হয়।',
                  ),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                if (contextData == null && !_contextFailed)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else ...[
                  _ChoiceTile(
                    selected: _choice == SalaryIncomeChoice.linkExisting,
                    enabled: ranked.isNotEmpty && !_isSaving,
                    title: context.tr(
                      'Link an existing income entry',
                      'আগের আয়ের এন্ট্রি লিংক করুন',
                    ),
                    subtitle: ranked.isEmpty
                        ? context.tr(
                            'No unlinked QAR income found for this '
                                'month or the next.',
                            'এই মাস বা পরের মাসে লিংক ছাড়া কোনো QAR '
                                'আয় পাওয়া যায়নি।',
                          )
                        : context.tr(
                            'The salary is already in Finance. The slip '
                                'will use that entry\'s amount, date and '
                                'account. Nothing new is added.',
                            'বেতন ইতিমধ্যে ফাইন্যান্সে আছে। স্লিপ সেই '
                                'এন্ট্রির পরিমাণ, তারিখ ও অ্যাকাউন্ট নেবে। '
                                'নতুন কিছু যোগ হবে না।',
                          ),
                    onTap: () => setState(() {
                      _userChose = true;
                      _choice = SalaryIncomeChoice.linkExisting;
                      _candidateId ??= ranked.first.transactionId;
                    }),
                  ),
                  if (_choice == SalaryIncomeChoice.linkExisting)
                    for (final candidate in ranked)
                      _CandidateTile(
                        candidate: candidate,
                        selected: _candidateId == candidate.transactionId,
                        exact: candidate.amountMinor == _targetMinor,
                        onTap: _isSaving
                            ? null
                            : () => _pickCandidate(candidate),
                      ),
                  _ChoiceTile(
                    selected: _choice == SalaryIncomeChoice.alreadyRecorded,
                    enabled: !_isSaving,
                    title: context.tr(
                      'Already recorded elsewhere — no new income',
                      'অন্য জায়গায় রেকর্ড করা আছে — নতুন আয় নয়',
                    ),
                    subtitle: context.tr(
                      'For example paid through Work receipts, a '
                          'recurring Salary month, or cash. The slip '
                          'records the amount only.',
                      'যেমন কাজের পেমেন্ট, রিকারিং বেতনের মাস, বা '
                          'নগদে পাওয়া। স্লিপ শুধু পরিমাণ লিখে রাখবে।',
                    ),
                    onTap: () => setState(() {
                      _userChose = true;
                      _choice = SalaryIncomeChoice.alreadyRecorded;
                    }),
                  ),
                  _ChoiceTile(
                    selected: _choice == SalaryIncomeChoice.createNew,
                    enabled: !_isSaving,
                    title: context.tr(
                      'Not recorded yet — add the income',
                      'এখনো রেকর্ড করা হয়নি — আয় যোগ করুন',
                    ),
                    subtitle: context.tr(
                      'Adds exactly one Salary income entry into the '
                          'account above. Only choose this if the money '
                          'is not in the app yet.',
                      'উপরের অ্যাকাউন্টে ঠিক একটি বেতনের আয় যোগ '
                          'হবে। টাকা অ্যাপে না থাকলেই কেবল এটি বেছে নিন।',
                    ),
                    onTap: () => setState(() {
                      _userChose = true;
                      _choice = SalaryIncomeChoice.createNew;
                    }),
                  ),
                ],
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed:
                      _isSaving || (contextData == null && !_contextFailed)
                      ? null
                      : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(
                    context.tr(
                      'Save as received',
                      'পাওয়া গেছে হিসেবে সেভ করুন',
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AlreadyRecordedWarning extends StatelessWidget {
  const _AlreadyRecordedWarning({required this.info});

  final SalaryAlreadyRecorded info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lines = <String>[
      if (info.workReceiptCount > 0)
        context.tr(
          '${info.workReceiptCount} work '
              '${info.workReceiptCount == 1 ? 'payment' : 'payments'} '
              'for this job/month totalling '
              '${Money.format(info.workReceiptTotalMinor)}'
              '${info.workReceiptPostedMinor > 0 ? ' (${Money.format(info.workReceiptPostedMinor)} already posted as income)' : ''}.',
          'এই চাকরি/মাসের জন্য ${info.workReceiptCount}টি কাজের '
              'পেমেন্ট, মোট ${Money.format(info.workReceiptTotalMinor)}'
              '${info.workReceiptPostedMinor > 0 ? ' (${Money.format(info.workReceiptPostedMinor)} ইতিমধ্যে আয় হিসেবে যোগ হয়েছে)' : ''}।',
        ),
      if (info.recurringCount > 0)
        context.tr(
          'A recurring income month (${info.recurringTitles.join(', ')}) '
              'was already confirmed for this period: '
              '${Money.format(info.recurringTotalMinor)}.',
          'এই সময়ের জন্য রিকারিং আয়ের মাস '
              '(${info.recurringTitles.join(', ')}) ইতিমধ্যে '
              'নিশ্চিত করা হয়েছে: ${Money.format(info.recurringTotalMinor)}।',
        ),
    ];
    return Card(
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.warning_amber_outlined,
              color: theme.colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr(
                      'This salary may already be recorded',
                      'এই বেতন হয়তো আগেই রেকর্ড করা আছে',
                    ),
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                  for (final line in lines)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        line,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({
    required this.selected,
    required this.enabled,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final bool selected;
  final bool enabled;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: enabled,
      leading: Icon(
        selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
        color: enabled ? Theme.of(context).colorScheme.primary : null,
      ),
      title: Text(title),
      subtitle: Text(subtitle),
      onTap: enabled ? onTap : null,
    );
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.selected,
    required this.exact,
    required this.onTap,
  });

  final SalaryIncomeCandidate candidate;
  final bool selected;
  final bool exact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final details = [
      salaryDateText(context, candidate.occurredOn),
      candidate.accountName,
      if (candidate.categoryName != null) candidate.categoryName!,
      if (candidate.note != null && candidate.note!.isNotEmpty) candidate.note!,
    ].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(left: 40),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          selected ? Icons.check_circle : Icons.circle_outlined,
          color: selected ? theme.colorScheme.primary : null,
        ),
        title: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(Money.format(candidate.amountMinor)),
            if (exact)
              Chip(
                label: Text(context.tr('Exact amount', 'ঠিক পরিমাণ')),
                visualDensity: VisualDensity.compact,
                labelStyle: const TextStyle(fontSize: 11),
                side: BorderSide.none,
              ),
          ],
        ),
        subtitle: Text(details, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: onTap,
      ),
    );
  }
}
