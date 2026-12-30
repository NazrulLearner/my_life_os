import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/bill_repository.dart';
import '../../domain/bill.dart';
import '../providers/account_provider.dart';
import '../providers/bill_provider.dart';
import 'bill_widgets.dart';

/// Opens Mark paid for one due period of a bill and returns
/// true when the payment was saved. The amount starts at the
/// fixed/estimate amount (empty for a variable bill with no
/// estimate), the account at the bill's own account, and the
/// date at today — all changeable, because the real payment is
/// what gets recorded.
Future<bool> showMarkBillPaidSheet(
  BuildContext context,
  BillOccurrence occurrence,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => MarkBillPaidSheet(occurrence: occurrence),
  );
  return saved == true;
}

/// Mark one bill period paid. Saving writes ONE expense
/// transaction plus the payment row (see BillRepository); the
/// same period can never be paid twice.
class MarkBillPaidSheet extends ConsumerStatefulWidget {
  const MarkBillPaidSheet({super.key, required this.occurrence});

  final BillOccurrence occurrence;

  @override
  ConsumerState<MarkBillPaidSheet> createState() => _MarkBillPaidSheetState();
}

class _MarkBillPaidSheetState extends ConsumerState<MarkBillPaidSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  final TextEditingController _noteController = TextEditingController();
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _isSaving = false;
  String? _accountError;

  Bill get _bill => widget.occurrence.bill;

  @override
  void initState() {
    super.initState();
    final expected = _bill.expectedMinor;
    _amountController = TextEditingController(
      text: expected == null ? '' : Money.toPlainText(expected),
    );
    _accountId = _bill.accountId;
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
      firstDate: DateTime(2000),
      // Paid means the money already went out: no future dates,
      // or the expense would not count in balances yet.
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Payment date', 'পরিশোধের তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Double-tap guard: a second tap while saving does nothing,
    // and the repository + UNIQUE constraint refuse a second
    // payment for the same period anyway.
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
          .read(billRepositoryProvider)
          .markPaid(
            billId: _bill.id,
            dueOn: widget.occurrence.dueOn,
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
              error is InvalidBillException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the payment'),
              'পরিশোধ সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final today = AppDates.today();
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
                  context.tr(
                    'Mark paid: ${_bill.name}',
                    'পরিশোধ করুন: ${_bill.name}',
                  ),
                  style: theme.textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'Due ${billDateText(context, widget.occurrence.dueOn)}'
                        ' · ${billStateText(context, widget.occurrence, today)}'
                        ' · ${_bill.categoryName}',
                    'শেষ তারিখ ${billDateText(context, widget.occurrence.dueOn)}'
                        ' · ${billStateText(context, widget.occurrence, today)}'
                        ' · ${_bill.categoryName}',
                  ),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  context.tr(
                    'Saving records one ${_bill.categoryName} '
                        'expense. This period can be paid only once.',
                    'সেভ করলে একটি ${_bill.categoryName} খরচ লেখা '
                        'হবে। এই সময়ের বিল একবারই পরিশোধ করা যাবে।',
                  ),
                  style: theme.textTheme.bodySmall,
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
                    labelText: context.tr('Amount paid', 'পরিশোধের পরিমাণ'),
                    prefixText: '${_bill.currencyCode} ',
                    helperText: _bill.isVariable
                        ? context.tr(
                            'This bill varies: enter the actual amount.',
                            'এই বিলের পরিমাণ বদলায়: আসল পরিমাণ লিখুন।',
                          )
                        : null,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final error = Money.validateAmountText(value);
                    if (error == null) return null;
                    return context.tr(error, 'সঠিক পরিমাণ লিখুন');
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
                    // Only same-currency accounts: the bill amount
                    // is in its account's currency.
                    final matching = [
                      for (final item in accountList)
                        if (item.account.currencyCode == _bill.currencyCode)
                          item,
                    ];
                    if (_accountId != null &&
                        !matching.any((a) => a.account.id == _accountId)) {
                      // The bill's own account may be archived now;
                      // start from the first matching active one.
                      _accountId = matching.isEmpty
                          ? null
                          : matching.first.account.id;
                    }
                    if (matching.isEmpty) {
                      return Text(
                        context.tr(
                          'No active ${_bill.currencyCode} account. '
                              'Unarchive or add one first.',
                          'কোনো সক্রিয় ${_bill.currencyCode} অ্যাকাউন্ট '
                              'নেই। আগে একটি যোগ করুন বা আর্কাইভ থেকে ফেরান।',
                        ),
                      );
                    }
                    return DropdownButtonFormField<int>(
                      initialValue: _accountId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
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
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(context.tr('Payment date', 'পরিশোধের তারিখ')),
                  subtitle: Text(billDateText(context, AppDates.toDb(_date))),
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
                  label: Text(context.tr('Save payment', 'পরিশোধ সেভ করুন')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
