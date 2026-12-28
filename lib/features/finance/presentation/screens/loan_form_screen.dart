import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/loan_repository.dart';
import '../../domain/loan.dart';
import '../providers/account_provider.dart';
import '../providers/finance_refresh.dart';
import '../providers/loan_provider.dart';

/// Add a Dena-Paona loan, or edit one.
///
/// Once part payments exist the kind, amount, account and date are
/// locked (the repository refuses them too): changing them under
/// recorded payments would make the remaining amount wrong.
class LoanFormScreen extends ConsumerStatefulWidget {
  const LoanFormScreen({super.key, this.loan, this.initialKind});

  final Loan? loan;
  final LoanKind? initialKind;

  @override
  ConsumerState<LoanFormScreen> createState() => _LoanFormScreenState();
}

class _LoanFormScreenState extends ConsumerState<LoanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _personController;
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;

  LoanKind _kind = LoanKind.gave;
  int? _accountId;
  DateTime _date = DateTime.now();
  DateTime? _dueDate;
  bool _isSaving = false;
  String? _accountError;

  bool get _isEditing => widget.loan != null;

  /// Locked once payments exist; see the class comment.
  bool get _locked => widget.loan?.hasPayments ?? false;

  @override
  void initState() {
    super.initState();
    final loan = widget.loan;
    _personController = TextEditingController(text: loan?.personName ?? '');
    _amountController = TextEditingController(
      text: loan == null ? '' : Money.toPlainText(loan.amountMinor),
    );
    _noteController = TextEditingController(text: loan?.note ?? '');
    _kind = loan?.kind ?? widget.initialKind ?? LoanKind.gave;
    if (loan != null) {
      _accountId = loan.accountId;
      _date = AppDates.fromDb(loan.occurredOn);
      _dueDate = loan.dueOn == null ? null : AppDates.fromDb(loan.dueOn!);
    }
  }

  @override
  void dispose() {
    _personController.dispose();
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      // A loan date in the future would move no balance yet and
      // confuse the remaining amount, so it is not allowed.
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Loan date', 'দেনা-পাওনার তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _pickDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _dueDate ?? _date.add(const Duration(days: 30)),
      firstDate: _date,
      lastDate: DateTime(2100),
      helpText: context.tr('Due date', 'ফেরতের শেষ তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _dueDate = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _save() async {
    // Double-tap guard: a second tap while saving does nothing, so
    // one loan can never be saved twice.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_accountId == null) {
      setState(
        () => _accountError = context.tr(
          'Please choose an account',
          'একটি অ্যাকাউন্ট বেছে নিন',
        ),
      );
      return;
    }
    final amountMinor = Money.parseToMinor(_amountController.text);
    if (amountMinor == null || amountMinor <= 0) return;

    setState(() => _isSaving = true);
    try {
      final repository = ref.read(loanRepositoryProvider);
      if (_isEditing) {
        await repository.updateLoan(
          id: widget.loan!.id,
          kind: _kind,
          personName: _personController.text,
          amountMinor: amountMinor,
          accountId: _accountId!,
          occurredOn: AppDates.toDb(_date),
          dueOn: _dueDate == null ? null : AppDates.toDb(_dueDate!),
          note: _noteController.text,
        );
      } else {
        await repository.addLoan(
          kind: _kind,
          personName: _personController.text,
          amountMinor: amountMinor,
          accountId: _accountId!,
          occurredOn: AppDates.toDb(_date),
          dueOn: _dueDate == null ? null : AppDates.toDb(_dueDate!),
          note: _noteController.text,
        );
      }
      refreshAllFinanceData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Dena-Paona saved', 'দেনা-পাওনা সেভ হয়েছে'),
          ),
        ),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      final message = context.tr(
        error is InvalidLoanException
            ? error.message
            : ErrorText.friendly(error, action: 'save the loan'),
        'দেনা-পাওনা সেভ করা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final pastPersons = ref.watch(pastPersonsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit loan', 'দেনা-পাওনা বদলান')
              : context.tr('Add loan', 'দেনা-পাওনা যোগ করুন'),
        ),
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load your accounts'),
                    'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(accountsProvider),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (accountList) {
          // Default to the first account for a new loan.
          if (!_isEditing && _accountId == null && accountList.isNotEmpty) {
            _accountId = accountList.first.account.id;
          }
          final accountItems = <DropdownMenuItem<int>>[
            for (final item in accountList)
              DropdownMenuItem(
                value: item.account.id,
                child: Text(
                  '${item.account.name} (${item.account.currencyCode})',
                ),
              ),
            // Editing a loan whose account was archived later: keep
            // it selectable so the form opens with its real value.
            if (_isEditing &&
                !accountList.any((a) => a.account.id == _accountId))
              DropdownMenuItem(
                value: _accountId,
                child: Text(
                  '${widget.loan!.accountName} '
                  '(${widget.loan!.currencyCode}, '
                  '${context.tr('archived', 'আর্কাইভ করা')})',
                ),
              ),
          ];
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                SegmentedButton<LoanKind>(
                  segments: [
                    ButtonSegment(
                      value: LoanKind.gave,
                      icon: const Icon(Icons.north_east),
                      label: Text(context.tr('I gave', 'আমি দিয়েছি')),
                    ),
                    ButtonSegment(
                      value: LoanKind.took,
                      icon: const Icon(Icons.south_west),
                      label: Text(context.tr('I took', 'আমি নিয়েছি')),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: _locked || _isSaving
                      ? null
                      : (selection) => setState(() => _kind = selection.first),
                ),
                const SizedBox(height: 8),
                Text(
                  _kind == LoanKind.gave
                      ? context.tr(
                          'Paona: this person owes you the money back.',
                          'পাওনা: এই মানুষটি আপনার টাকা ফেরত দেবে।',
                        )
                      : context.tr(
                          'Dena: you owe this person the money back.',
                          'দেনা: এই মানুষটির টাকা আপনি ফেরত দেবেন।',
                        ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (_locked) ...[
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          const Icon(Icons.lock_outline, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              context.tr(
                                'Part payments already exist, so the '
                                    'amount, account and date are locked. '
                                    'Delete the payments first to change '
                                    'them.',
                                'আংশিক ফেরত ইতিমধ্যে আছে, তাই পরিমাণ, '
                                    'অ্যাকাউন্ট ও তারিখ বদলানো যাবে না। '
                                    'বদলাতে হলে আগে ফেরতগুলো মুছুন।',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Autocomplete<String>(
                  initialValue: TextEditingValue(text: _personController.text),
                  optionsBuilder: (value) {
                    final query = value.text.trim().toLowerCase();
                    if (query.isEmpty) return pastPersons;
                    return pastPersons.where(
                      (name) => name.toLowerCase().contains(query),
                    );
                  },
                  onSelected: (name) => _personController.text = name,
                  fieldViewBuilder:
                      (context, controller, focusNode, onFieldSubmitted) {
                        return TextFormField(
                          controller: controller,
                          focusNode: focusNode,
                          enabled: !_isSaving,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: context.tr('Person name', 'মানুষের নাম'),
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (value) => _personController.text = value,
                          validator: (value) => (value ?? '').trim().isEmpty
                              ? context.tr(
                                  'Enter the person\'s name',
                                  'মানুষের নাম লিখুন',
                                )
                              : null,
                        );
                      },
                ),
                const SizedBox(height: 20),
                TextFormField(
                  controller: _amountController,
                  enabled: !_locked && !_isSaving,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                  ],
                  decoration: InputDecoration(
                    labelText: context.tr('Amount', 'পরিমাণ'),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final error = Money.validateAmountText(value);
                    if (error == null) return null;
                    return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                  },
                ),
                const SizedBox(height: 20),
                if (accountList.isEmpty && !_isEditing)
                  Text(
                    context.tr(
                      'Add an account first (Finance > Accounts), then '
                          'record the loan.',
                      'আগে একটি অ্যাকাউন্ট যোগ করুন (Finance > Accounts), '
                          'তারপর দেনা-পাওনা লিখুন।',
                    ),
                  )
                else
                  DropdownButtonFormField<int>(
                    initialValue: _accountId,
                    decoration: InputDecoration(
                      labelText: _kind == LoanKind.gave
                          ? context.tr(
                              'Money went from',
                              'টাকা গেছে যে অ্যাকাউন্ট থেকে',
                            )
                          : context.tr(
                              'Money came into',
                              'টাকা এসেছে যে অ্যাকাউন্টে',
                            ),
                      border: const OutlineInputBorder(),
                      errorText: _accountError,
                    ),
                    items: accountItems,
                    onChanged: _locked || _isSaving
                        ? null
                        : (value) => setState(() {
                            _accountId = value;
                            _accountError = null;
                          }),
                  ),
                const SizedBox(height: 20),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(context.tr('Loan date', 'তারিখ')),
                  subtitle: Text(AppDates.display(_date)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _locked || _isSaving ? null : _pickDate,
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.schedule),
                  title: Text(
                    context.tr(
                      'Due date (optional)',
                      'ফেরতের শেষ তারিখ (ঐচ্ছিক)',
                    ),
                  ),
                  subtitle: Text(
                    _dueDate == null
                        ? context.tr('No due date', 'শেষ তারিখ নেই')
                        : AppDates.display(_dueDate!),
                  ),
                  trailing: _dueDate == null
                      ? const Icon(Icons.edit_outlined)
                      : IconButton(
                          icon: const Icon(Icons.close),
                          tooltip: context.tr(
                            'Clear due date',
                            'শেষ তারিখ মুছুন',
                          ),
                          onPressed: _isSaving
                              ? null
                              : () => setState(() => _dueDate = null),
                        ),
                  onTap: _isSaving ? null : _pickDueDate,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _noteController,
                  enabled: !_isSaving,
                  maxLines: 2,
                  decoration: InputDecoration(
                    labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 28),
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
                    _isEditing
                        ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                        : context.tr('Save loan', 'সেভ করুন'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
