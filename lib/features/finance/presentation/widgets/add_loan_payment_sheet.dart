import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/loan_repository.dart';
import '../../domain/loan.dart';
import '../providers/account_provider.dart';
import '../providers/loan_provider.dart';

/// Opens the add-payment sheet for [loan] and returns true when a
/// payment was saved. Used by the loan detail screen and by the
/// Dena-Paona list's + menu (after picking the person), so both
/// flows share every guard: no overpayment, same-currency account,
/// payment date rules, double-tap protection.
Future<bool> showAddLoanPaymentSheet(BuildContext context, Loan loan) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => AddLoanPaymentSheet(loan: loan),
  );
  return saved == true;
}

/// Add one part payment. The amount starts at the full remaining
/// amount; typing a smaller amount records a part payment. More
/// than the remaining amount is refused here and in the repository.
class AddLoanPaymentSheet extends ConsumerStatefulWidget {
  const AddLoanPaymentSheet({super.key, required this.loan});

  final Loan loan;

  @override
  ConsumerState<AddLoanPaymentSheet> createState() =>
      _AddLoanPaymentSheetState();
}

class _AddLoanPaymentSheetState extends ConsumerState<AddLoanPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  final TextEditingController _noteController = TextEditingController();
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _isSaving = false;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: Money.toPlainText(widget.loan.remainingMinor),
    );
    _accountId = widget.loan.accountId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: AppDates.fromDb(widget.loan.occurredOn),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Payment date', 'ফেরতের তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Double-tap guard, same as the loan form.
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
      await ref
          .read(loanRepositoryProvider)
          .addPayment(
            loanId: widget.loan.id,
            amountMinor: amountMinor,
            accountId: _accountId!,
            paidOn: AppDates.toDb(_date),
            note: _noteController.text,
          );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidLoanException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the payment'),
              'ফেরত সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final loan = widget.loan;
    final accounts = ref.watch(accountsProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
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
                  loan.kind == LoanKind.gave
                      ? context.tr(
                          'Payment received from ${loan.personName}',
                          '${loan.personName} ফেরত দিয়েছে',
                        )
                      : context.tr(
                          'Payment paid to ${loan.personName}',
                          '${loan.personName}-কে ফেরত দিয়েছি',
                        ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'Remaining: ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}. '
                        'A part payment is fine; more than the remaining '
                        'amount is not allowed.',
                    'বাকি: ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}। '
                        'আংশিক ফেরত চলবে; বাকির বেশি দেওয়া যাবে না।',
                  ),
                ),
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
                    labelText: context.tr('Amount', 'পরিমাণ'),
                    prefixText: '${loan.currencyCode} ',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final error = Money.validateAmountText(value);
                    if (error != null) {
                      return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                    }
                    final minor = Money.parseToMinor(value ?? '');
                    if (minor != null && minor > loan.remainingMinor) {
                      return context.tr(
                        'More than the remaining '
                            '${Money.format(loan.remainingMinor, currency: loan.currencyCode)}',
                        'বাকি ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}-এর বেশি',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                accounts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text(
                    context.tr(
                      ErrorText.friendly(error, action: 'load your accounts'),
                      'অ্যাকাউন্ট লোড করা যায়নি।',
                    ),
                  ),
                  data: (accountList) {
                    // Only same-currency accounts: mixing currencies
                    // would make the remaining amount wrong.
                    final matching = [
                      for (final item in accountList)
                        if (item.account.currencyCode == loan.currencyCode)
                          item,
                    ];
                    if (_accountId != null &&
                        !matching.any((a) => a.account.id == _accountId)) {
                      // The loan's own account may be archived now;
                      // start from the first matching active account.
                      _accountId = matching.isEmpty
                          ? null
                          : matching.first.account.id;
                    }
                    if (matching.isEmpty) {
                      return Text(
                        context.tr(
                          'No active ${loan.currencyCode} account. '
                              'Unarchive or add one first.',
                          'কোনো সক্রিয় ${loan.currencyCode} অ্যাকাউন্ট নেই। '
                              'আগে একটি যোগ করুন বা আর্কাইভ থেকে ফেরান।',
                        ),
                      );
                    }
                    return DropdownButtonFormField<int>(
                      initialValue: _accountId,
                      decoration: InputDecoration(
                        labelText: loan.kind == LoanKind.gave
                            ? context.tr(
                                'Money came into',
                                'টাকা এসেছে যে অ্যাকাউন্টে',
                              )
                            : context.tr(
                                'Money went from',
                                'টাকা গেছে যে অ্যাকাউন্ট থেকে',
                              ),
                        border: const OutlineInputBorder(),
                        errorText: _accountError,
                      ),
                      items: [
                        for (final item in matching)
                          DropdownMenuItem(
                            value: item.account.id,
                            child: Text(item.account.name),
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
                  title: Text(context.tr('Payment date', 'ফেরতের তারিখ')),
                  subtitle: Text(AppDates.display(_date)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _isSaving ? null : _pickDate,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _noteController,
                  enabled: !_isSaving,
                  decoration: InputDecoration(
                    labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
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
                  label: Text(context.tr('Save payment', 'ফেরত সেভ করুন')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
