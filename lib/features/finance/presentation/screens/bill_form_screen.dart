import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/bill_repository.dart';
import '../../domain/bill.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/bill_provider.dart';
import '../providers/category_provider.dart';
import '../widgets/bill_widgets.dart';

/// Add a bill, or edit one.
///
/// A bill alone moves no money; only Mark paid records the
/// expense. Once payments exist the category, frequency and
/// first due date are locked (the repository refuses them too):
/// changing them under recorded payments would make the paid
/// history wrong. The account may then move only within the
/// same currency.
class BillFormScreen extends ConsumerStatefulWidget {
  const BillFormScreen({super.key, this.bill});

  final Bill? bill;

  @override
  ConsumerState<BillFormScreen> createState() => _BillFormScreenState();
}

class _BillFormScreenState extends ConsumerState<BillFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _remindController;
  late final TextEditingController _noteController;

  bool _isVariable = false;
  int? _accountId;
  int? _categoryId;
  BillFrequency _frequency = BillFrequency.monthly;
  DateTime _anchorDate = DateTime.now();
  bool _isActive = true;
  bool _isSaving = false;
  String? _accountError;
  String? _categoryError;

  bool get _isEditing => widget.bill != null;

  /// Locked once payments exist; see the class comment.
  bool get _locked => widget.bill?.hasPayments ?? false;

  @override
  void initState() {
    super.initState();
    final bill = widget.bill;
    _nameController = TextEditingController(text: bill?.name ?? '');
    _amountController = TextEditingController(
      text: bill?.amountMinor == null
          ? ''
          : Money.toPlainText(bill!.amountMinor!),
    );
    _remindController = TextEditingController(
      text: '${bill?.remindDaysBefore ?? 3}',
    );
    _noteController = TextEditingController(text: bill?.note ?? '');
    if (bill != null) {
      _isVariable = bill.isVariable;
      _accountId = bill.accountId;
      _categoryId = bill.categoryId;
      _frequency = bill.frequency;
      _anchorDate = AppDates.fromDb(bill.anchorDate);
      _isActive = bill.isActive;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _remindController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickAnchorDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _anchorDate,
      // A bill may have started in the past (its old dues then
      // show as overdue until paid or deactivated) or start in
      // the future.
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: context.tr('First due date', 'প্রথম শেষ তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _anchorDate = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _save() async {
    // Double-tap guard: a second tap while saving does nothing,
    // so one bill can never be saved twice.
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
    if (_categoryId == null) {
      setState(
        () => _categoryError = context.tr(
          'Please choose a category',
          'একটি ক্যাটাগরি বেছে নিন',
        ),
      );
      return;
    }
    final remindDays = int.tryParse(_remindController.text.trim());
    if (remindDays == null) return;
    final amountText = _amountController.text.trim();
    final amountMinor = amountText.isEmpty
        ? null
        : Money.parseToMinor(amountText);
    if (amountText.isNotEmpty && (amountMinor == null || amountMinor <= 0)) {
      return;
    }

    setState(() => _isSaving = true);
    try {
      final repository = ref.read(billRepositoryProvider);
      if (_isEditing) {
        await repository.updateBill(
          id: widget.bill!.id,
          name: _nameController.text,
          amountMinor: amountMinor,
          isVariable: _isVariable,
          accountId: _accountId!,
          categoryId: _categoryId!,
          frequency: _frequency,
          anchorDate: AppDates.toDb(_anchorDate),
          remindDaysBefore: remindDays,
          isActive: _isActive,
          note: _noteController.text,
        );
      } else {
        await repository.addBill(
          name: _nameController.text,
          amountMinor: amountMinor,
          isVariable: _isVariable,
          accountId: _accountId!,
          categoryId: _categoryId!,
          frequency: _frequency,
          anchorDate: AppDates.toDb(_anchorDate),
          remindDaysBefore: remindDays,
          isActive: _isActive,
          note: _noteController.text,
        );
      }
      // An active bill gets a phone reminder; ask permission now
      // (only when he saves such a bill, never on app open).
      if (_isActive) {
        try {
          await ref.read(billReminderServiceProvider).requestPermission();
        } catch (_) {
          // The in-app overdue summary still shows; not fatal.
        }
      }
      refreshBillsData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Bill saved', 'বিল সেভ হয়েছে'))),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidBillException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the bill'),
              'বিল সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final accounts = ref.watch(accountsProvider);
    final categories = ref.watch(categoriesProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit bill', 'বিল বদলান')
              : context.tr('Add bill', 'বিল যোগ করুন'),
        ),
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _LoadError(
          message: context.tr(
            ErrorText.friendly(error, action: 'load your accounts'),
            'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(accountsProvider),
        ),
        data: (accountList) => categories.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _LoadError(
            message: context.tr(
              ErrorText.friendly(error, action: 'load your categories'),
              'ক্যাটাগরি লোড করা যায়নি। আবার চেষ্টা করুন।',
            ),
            onRetry: () => ref.invalidate(categoriesProvider),
          ),
          data: (categoryList) {
            final expenseCategories = [
              for (final category in categoryList)
                if (category.kind == TransactionType.expense) category,
            ];
            // Defaults for a new bill: first account, and the
            // Bills category when it exists.
            if (!_isEditing && _accountId == null && accountList.isNotEmpty) {
              _accountId = accountList.first.account.id;
            }
            if (!_isEditing && _categoryId == null) {
              for (final category in expenseCategories) {
                if (category.name.toLowerCase() == 'bills') {
                  _categoryId = category.id;
                  break;
                }
              }
              _categoryId ??= expenseCategories.isEmpty
                  ? null
                  : expenseCategories.first.id;
            }
            // With payments, the account may move only within
            // the same currency (repository enforces it too).
            final accountItems = <DropdownMenuItem<int>>[
              for (final item in accountList)
                if (!_locked ||
                    item.account.currencyCode == widget.bill!.currencyCode)
                  DropdownMenuItem(
                    value: item.account.id,
                    child: Text(
                      '${item.account.name} (${item.account.currencyCode})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              // Editing a bill whose account was archived later:
              // keep it selectable so the form opens truthfully.
              if (_isEditing &&
                  !accountList.any((a) => a.account.id == _accountId))
                DropdownMenuItem(
                  value: _accountId,
                  child: Text(
                    '${widget.bill!.accountName} '
                    '(${widget.bill!.currencyCode}, '
                    '${context.tr('archived', 'আর্কাইভ করা')})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ];
            final categoryItems = <DropdownMenuItem<int>>[
              for (final category in expenseCategories)
                DropdownMenuItem(
                  value: category.id,
                  child: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (_isEditing &&
                  !expenseCategories.any((c) => c.id == _categoryId))
                DropdownMenuItem(
                  value: _categoryId,
                  child: Text(
                    '${widget.bill!.categoryName} '
                    '(${context.tr('archived', 'আর্কাইভ করা')})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ];
            return Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  if (_locked) ...[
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
                                  'Payments already exist, so the '
                                      'category, frequency and first '
                                      'due date are locked. Changing '
                                      'them would make the paid '
                                      'history wrong.',
                                  'পরিশোধ ইতিমধ্যে আছে, তাই ক্যাটাগরি, '
                                      'কত দিন পরপর ও প্রথম শেষ তারিখ '
                                      'বদলানো যাবে না। বদলালে পরিশোধের '
                                      'ইতিহাস ভুল হয়ে যাবে।',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  TextFormField(
                    controller: _nameController,
                    enabled: !_isSaving,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: context.tr('Bill name', 'বিলের নাম'),
                      hintText: context.tr(
                        'e.g. Room rent, Internet, Electricity',
                        'যেমন: বাসা ভাড়া, ইন্টারনেট, বিদ্যুৎ',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) => (value ?? '').trim().isEmpty
                        ? context.tr('Enter a name', 'নাম লিখুন')
                        : null,
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('Amount varies', 'পরিমাণ বদলায়')),
                    subtitle: Text(
                      context.tr(
                        'Like electricity: each time is different, '
                            'and Mark paid asks the actual amount.',
                        'বিদ্যুতের মতো: প্রতিবার আলাদা, পরিশোধের '
                            'সময় আসল পরিমাণ লিখতে হবে।',
                      ),
                    ),
                    value: _isVariable,
                    onChanged: _isSaving
                        ? null
                        : (value) => setState(() => _isVariable = value),
                  ),
                  const SizedBox(height: 12),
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
                      labelText: _isVariable
                          ? context.tr(
                              'Estimated amount (optional)',
                              'আনুমানিক পরিমাণ (ঐচ্ছিক)',
                            )
                          : context.tr('Fixed amount', 'নির্দিষ্ট পরিমাণ'),
                      helperText: _isVariable
                          ? context.tr(
                              'Only for planning the month total.',
                              'শুধু মাসের মোট হিসাবের জন্য।',
                            )
                          : null,
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final error = Money.validateAmountText(
                        value,
                        allowEmpty: _isVariable,
                      );
                      if (error == null) return null;
                      return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                    },
                  ),
                  const SizedBox(height: 20),
                  if (accountList.isEmpty && !_isEditing)
                    Text(
                      context.tr(
                        'Add an account first (Finance > Accounts), '
                            'then add the bill.',
                        'আগে একটি অ্যাকাউন্ট যোগ করুন (Finance > '
                            'Accounts), তারপর বিল যোগ করুন।',
                      ),
                    )
                  else
                    DropdownButtonFormField<int>(
                      initialValue: _accountId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Paid from account',
                          'যে অ্যাকাউন্ট থেকে পরিশোধ হয়',
                        ),
                        border: const OutlineInputBorder(),
                        errorText: _accountError,
                      ),
                      items: accountItems,
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() {
                              _accountId = value;
                              _accountError = null;
                            }),
                    ),
                  const SizedBox(height: 20),
                  if (expenseCategories.isEmpty && !_isEditing)
                    Text(
                      context.tr(
                        'Add an expense category first, then add '
                            'the bill.',
                        'আগে একটি খরচের ক্যাটাগরি যোগ করুন, তারপর '
                            'বিল যোগ করুন।',
                      ),
                    )
                  else
                    DropdownButtonFormField<int>(
                      initialValue: _categoryId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          'Expense category',
                          'খরচের ক্যাটাগরি',
                        ),
                        helperText: context.tr(
                          'Mark paid records the expense here.',
                          'পরিশোধ করলে খরচ এই ক্যাটাগরিতে লেখা হবে।',
                        ),
                        border: const OutlineInputBorder(),
                        errorText: _categoryError,
                      ),
                      items: categoryItems,
                      onChanged: _locked || _isSaving
                          ? null
                          : (value) => setState(() {
                              _categoryId = value;
                              _categoryError = null;
                            }),
                    ),
                  const SizedBox(height: 20),
                  DropdownButtonFormField<BillFrequency>(
                    initialValue: _frequency,
                    decoration: InputDecoration(
                      labelText: context.tr('How often', 'কত দিন পরপর'),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final frequency in BillFrequency.values)
                        DropdownMenuItem(
                          value: frequency,
                          child: Text(billFrequencyLabel(context, frequency)),
                        ),
                    ],
                    onChanged: _locked || _isSaving
                        ? null
                        : (value) {
                            if (value != null) {
                              setState(() => _frequency = value);
                            }
                          },
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.event_outlined),
                    title: Text(
                      context.tr('First due date', 'প্রথম শেষ তারিখ'),
                    ),
                    subtitle: Text(
                      '${billDateText(context, AppDates.toDb(_anchorDate))}'
                      '${_frequency == BillFrequency.monthly ? context.tr(' · then the same day each month (month-end clamps)', ' · তারপর প্রতি মাসে একই দিনে') : ''}'
                      '${_frequency == BillFrequency.weekly ? context.tr(' · then every 7 days', ' · তারপর প্রতি ৭ দিনে') : ''}'
                      '${_frequency == BillFrequency.yearly ? context.tr(' · then the same date each year', ' · তারপর প্রতি বছর একই তারিখে') : ''}',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: _locked || _isSaving ? null : _pickAnchorDate,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _remindController,
                    enabled: !_isSaving,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: context.tr(
                        'Remind days before due date',
                        'শেষ তারিখের কত দিন আগে মনে করিয়ে দেবে',
                      ),
                      helperText: context.tr(
                        '0 = on the due day. Between 0 and 30.',
                        '০ = শেষ দিনে। ০ থেকে ৩০-এর মধ্যে।',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    validator: (value) {
                      final days = int.tryParse((value ?? '').trim());
                      if (days == null || days < 0 || days > 30) {
                        return context.tr(
                          'Enter a number between 0 and 30',
                          '০ থেকে ৩০-এর মধ্যে সংখ্যা লিখুন',
                        );
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.tr('Active', 'চালু আছে')),
                    subtitle: Text(
                      context.tr(
                        'Off stops future dues and reminders; '
                            'payment history stays.',
                        'বন্ধ করলে ভবিষ্যতের বিল ও মনে করানো বন্ধ '
                            'হবে; পরিশোধের ইতিহাস থাকবে।',
                      ),
                    ),
                    value: _isActive,
                    onChanged: _isSaving
                        ? null
                        : (value) => setState(() => _isActive = value),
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
                          : context.tr('Save bill', 'সেভ করুন'),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}
