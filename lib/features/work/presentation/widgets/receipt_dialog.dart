import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../domain/work_entry.dart';
import '../providers/work_provider.dart';

/// "Receive payment" dialog for a work entry (also used to edit a
/// receipt when [receipt] is given). The money can be posted as
/// income into a chosen account, or recorded without an account
/// (cash that is not tracked in an account).
Future<void> showReceiptDialog(
  BuildContext context,
  WidgetRef ref, {
  required WorkEntry entry,
  WorkReceipt? receipt,
}) async {
  final saved = await showDialog<bool>(
    context: context,
    builder: (context) => _ReceiptDialog(entry: entry, receipt: receipt),
  );
  if (saved == true && context.mounted) {
    refreshWorkData(ref);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          receipt == null
              ? context.tr('Payment recorded.', 'পেমেন্ট রেকর্ড করা হয়েছে।')
              : context.tr('Payment updated.', 'পেমেন্ট আপডেট করা হয়েছে।'),
        ),
      ),
    );
  }
}

class _ReceiptDialog extends ConsumerStatefulWidget {
  const _ReceiptDialog({required this.entry, this.receipt});

  final WorkEntry entry;
  final WorkReceipt? receipt;

  @override
  ConsumerState<_ReceiptDialog> createState() => _ReceiptDialogState();
}

class _ReceiptDialogState extends ConsumerState<_ReceiptDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late DateTime _date;
  int? _accountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final receipt = widget.receipt;
    final owed = widget.entry.owedMinor;
    _amount = TextEditingController(
      text: receipt != null
          ? Money.toPlainText(receipt.amountMinor)
          : (owed != null && owed > 0 ? Money.toPlainText(owed) : ''),
    );
    _note = TextEditingController(text: receipt?.note ?? '');
    _date = receipt != null
        ? AppDates.fromDb(receipt.receivedOn)
        : DateTime.now();
    _accountId = receipt?.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = Money.parseToMinor(_amount.text)!;
    setState(() => _saving = true);
    try {
      final repository = ref.read(workRepositoryProvider);
      final receipt = widget.receipt;
      if (receipt == null) {
        await repository.addReceipt(
          entryId: widget.entry.id,
          amountMinor: amountMinor,
          receivedOn: AppDates.toDb(_date),
          accountId: _accountId,
          note: _note.text,
        );
      } else {
        await repository.updateReceipt(
          receiptId: receipt.id,
          amountMinor: amountMinor,
          receivedOn: AppDates.toDb(_date),
          accountId: _accountId,
          note: _note.text,
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'save the payment')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final owed = widget.entry.owedMinor;
    return AlertDialog(
      title: Text(
        widget.receipt == null
            ? context.tr('Receive payment', 'পেমেন্ট নিন')
            : context.tr('Edit payment', 'পেমেন্ট এডিট করুন'),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                owed == null
                    ? context.tr(
                        'Promised amount is not known for this work.',
                        'এই কাজের প্রতিশ্রুত টাকার পরিমাণ জানা নেই।',
                      )
                    : owed > 0
                    ? context.tr(
                        'Still owed: ${Money.format(owed)}',
                        'এখনো বাকি: ${Money.format(owed)}',
                      )
                    : context.tr(
                        'This work is fully paid.',
                        'এই কাজের পুরো টাকা পাওয়া গেছে।',
                      ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Amount received (QAR)',
                    'পাওয়া টাকার পরিমাণ (QAR)',
                  ),
                  prefixText: 'QAR ',
                ),
                validator: (value) => Money.validateAmountText(value),
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: Text(context.tr('Received on', 'পাওয়ার তারিখ')),
                subtitle: Text(AppDates.display(_date)),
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
              accounts.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    Text(ErrorText.friendly(error, action: 'save the payment')),
                data: (list) => DropdownButtonFormField<int?>(
                  initialValue: _accountId,
                  decoration: InputDecoration(
                    labelText: context.tr(
                      'Add to account as income',
                      'আয় হিসেবে অ্যাকাউন্টে যোগ করুন',
                    ),
                  ),
                  items: [
                    DropdownMenuItem<int?>(
                      value: null,
                      child: Text(
                        context.tr(
                          'No account (record only)',
                          'অ্যাকাউন্ট নেই (শুধু রেকর্ড)',
                        ),
                      ),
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
                  onChanged: (value) => setState(() => _accountId = value),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: Text(context.tr('Cancel', 'বাতিল')),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(
            _saving
                ? context.tr('Saving…', 'সেভ হচ্ছে…')
                : context.tr('Save', 'সেভ করুন'),
          ),
        ),
      ],
    );
  }
}
