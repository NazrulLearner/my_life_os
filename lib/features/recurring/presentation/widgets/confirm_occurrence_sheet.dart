import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../domain/recurring.dart';
import '../providers/recurring_provider.dart';

/// The ask-first confirmation sheet: "Salary expected this month —
/// received?" He enters the REAL amount (prefilled only when the
/// rule knows it, like rent; empty when it varies, like salary) and
/// the REAL date (today by default), picks the account, and only
/// then does anything post. Returns true when confirmed.
Future<bool> showConfirmOccurrenceSheet(
  BuildContext context,
  WidgetRef ref, {
  required RecurringItem item,
}) async {
  final confirmed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => _ConfirmSheet(item: item),
  );
  if (confirmed == true && context.mounted) {
    refreshRecurringData(ref);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            '${item.rule.title} confirmed and posted.',
            '${item.rule.title} নিশ্চিত করে পোস্ট করা হয়েছে।',
          ),
        ),
      ),
    );
    return true;
  }
  return false;
}

class _ConfirmSheet extends ConsumerStatefulWidget {
  const _ConfirmSheet({required this.item});

  final RecurringItem item;

  @override
  ConsumerState<_ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<_ConfirmSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amount;
  late DateTime _date;
  late int? _accountId;
  bool _saving = false;

  RecurringRule get _rule => widget.item.rule;
  bool get _isIncome => _rule.kind == TransactionType.income;

  @override
  void initState() {
    super.initState();
    final expected = _rule.amountMinor;
    _amount = TextEditingController(
      text: expected == null ? '' : Money.toPlainText(expected),
    );
    _date = DateTime.now();
    _accountId = _rule.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final accountId = _accountId;
    if (accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Please choose an account.',
              'একটি অ্যাকাউন্ট বেছে নিন।',
            ),
          ),
        ),
      );
      return;
    }
    final amountMinor = Money.parseToMinor(_amount.text);
    if (amountMinor == null || amountMinor <= 0) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(recurringRepositoryProvider)
          .confirm(
            occurrenceId: widget.item.occurrence.id,
            amountMinor: amountMinor,
            occurredOn: AppDates.toDb(_date),
            accountId: accountId,
          );
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'confirm this')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider);
    final today = AppDates.today();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          16,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                RecurringMath.confirmQuestion(
                  widget.item,
                  today,
                  bangla: context.isBangla,
                ),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _rule.amountVaries
                    ? context.tr(
                        'The amount varies, so enter what really '
                        '${_isIncome ? 'arrived' : 'was paid'} and on '
                        'which date. Nothing posts until you confirm.',
                        _isIncome
                            ? 'টাকার পরিমাণ বদলায়, তাই আসলে কত এসেছে আর কোন '
                                  'তারিখে এসেছে তা লিখুন। নিশ্চিত না করা পর্যন্ত '
                                  'কিছু পোস্ট হবে না।'
                            : 'টাকার পরিমাণ বদলায়, তাই আসলে কত দেওয়া হয়েছে আর '
                                  'কোন তারিখে দেওয়া হয়েছে তা লিখুন। নিশ্চিত না '
                                  'করা পর্যন্ত কিছু পোস্ট হবে না।',
                      )
                    : context.tr(
                        'Check the amount and date, change them if the '
                        'real ${_isIncome ? 'payment' : 'bill'} was '
                        'different. Nothing posts until you confirm.',
                        _isIncome
                            ? 'টাকার পরিমাণ আর তারিখ দেখে নিন, আসল পেমেন্ট '
                                  'আলাদা হলে বদলে দিন। নিশ্চিত না করা পর্যন্ত '
                                  'কিছু পোস্ট হবে না।'
                            : 'টাকার পরিমাণ আর তারিখ দেখে নিন, আসল বিল '
                                  'আলাদা হলে বদলে দিন। নিশ্চিত না করা পর্যন্ত '
                                  'কিছু পোস্ট হবে না।',
                      ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amount,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: _isIncome
                      ? context.tr('Amount received', 'পাওয়া টাকার পরিমাণ')
                      : context.tr('Amount paid', 'দেওয়া টাকার পরিমাণ'),
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                ),
                validator: Money.validateAmountText,
                autovalidateMode: AutovalidateMode.onUserInteraction,
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.calendar_today_outlined),
                title: Text(
                  _isIncome
                      ? context.tr('Received on', 'পাওয়ার তারিখ')
                      : context.tr('Paid on', 'দেওয়ার তারিখ'),
                ),
                subtitle: Text(AppDates.display(_date)),
                trailing: const Icon(Icons.edit_outlined),
                onTap: _saving
                    ? null
                    : () async {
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
                    Text(ErrorText.friendly(error, action: 'load accounts')),
                data: (list) {
                  // The rule's account may have been archived since;
                  // then he must pick an active one here.
                  final effective =
                      list.any((item) => item.account.id == _accountId)
                      ? _accountId
                      : null;
                  if (effective != _accountId) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() => _accountId = effective);
                    });
                  }
                  return DropdownButtonFormField<int>(
                    key: ValueKey('recurring-account-$effective'),
                    initialValue: effective,
                    decoration: InputDecoration(
                      labelText: _isIncome
                          ? context.tr('Received into', 'যে অ্যাকাউন্টে এসেছে')
                          : context.tr(
                              'Paid from',
                              'যে অ্যাকাউন্ট থেকে দেওয়া হয়েছে',
                            ),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final item in list)
                        DropdownMenuItem<int>(
                          value: item.account.id,
                          child: Text(item.account.name),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) => setState(() => _accountId = value),
                  );
                },
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: Text(context.tr('Not yet', 'এখনো নয়')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _isIncome
                                  ? context.tr(
                                      'Yes, received',
                                      'হ্যাঁ, পেয়েছি',
                                    )
                                  : context.tr('Yes, paid', 'হ্যাঁ, দিয়েছি'),
                            ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
