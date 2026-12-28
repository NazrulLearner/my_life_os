import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../finance/presentation/providers/account_provider.dart';
import '../../../finance/presentation/providers/category_provider.dart';
import '../../domain/recurring.dart';
import '../providers/recurring_provider.dart';

/// Add / edit a recurring rule.
///
/// The two shapes of his real life are offered as starting points:
/// "Salary (varies)" — amount and day unknown, the app asks each
/// month and he enters the real amount/date when it arrives; and
/// "Room rent (10th)" — fixed amount, fixed day, reminded before.
/// Nothing ever posts by itself.
class RecurringRuleFormScreen extends ConsumerStatefulWidget {
  const RecurringRuleFormScreen({super.key, this.rule});

  final RecurringRule? rule;

  @override
  ConsumerState<RecurringRuleFormScreen> createState() =>
      _RecurringRuleFormScreenState();
}

class _RecurringRuleFormScreenState
    extends ConsumerState<RecurringRuleFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _amount;
  late final TextEditingController _note;
  late TransactionType _kind;
  late bool _amountVaries;
  late bool _anyDay;
  late int _dayOfMonth;
  late int _remindDaysBefore;
  late bool _isActive;
  int? _accountId;
  int? _categoryId;
  bool _submitted = false;
  bool _saving = false;

  bool get _isEditing => widget.rule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.rule;
    _title = TextEditingController(text: rule?.title ?? '');
    _amount = TextEditingController(
      text: rule?.amountMinor == null
          ? ''
          : Money.toPlainText(rule!.amountMinor!),
    );
    _note = TextEditingController(text: rule?.note ?? '');
    _kind = rule?.kind ?? TransactionType.income;
    _amountVaries = rule == null ? true : rule.amountVaries;
    _anyDay = rule == null ? true : rule.isFlexibleDay;
    _dayOfMonth = rule?.dayOfMonth ?? 10;
    _remindDaysBefore = rule?.remindDaysBefore ?? 3;
    _isActive = rule?.isActive ?? true;
    _accountId = rule?.accountId;
    _categoryId = rule?.categoryId;
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _applyPreset({required bool salary}) {
    setState(() {
      if (salary) {
        _kind = TransactionType.income;
        _title.text = context.tr('Salary', 'বেতন');
        _amountVaries = true;
        _amount.clear();
        _anyDay = true;
        _categoryId = _categoryIdNamed('Salary', TransactionType.income);
      } else {
        _kind = TransactionType.expense;
        _title.text = context.tr('Room rent', 'রুম ভাড়া');
        _amountVaries = false;
        _anyDay = false;
        _dayOfMonth = 10;
        _remindDaysBefore = 3;
        _categoryId = _categoryIdNamed('Bills', TransactionType.expense);
      }
    });
  }

  int? _categoryIdNamed(String name, TransactionType kind) {
    final categories = ref.read(categoriesProvider).value ?? const [];
    for (final category in categories) {
      if (category.kind == kind &&
          category.name.toLowerCase() == name.toLowerCase()) {
        return category.id;
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _submitted = true);
    if (!_formKey.currentState!.validate()) return;
    if (_accountId == null || _categoryId == null) return;
    final amountMinor = _amountVaries ? null : Money.parseToMinor(_amount.text);
    if (!_amountVaries && (amountMinor == null || amountMinor <= 0)) return;

    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    try {
      final repository = ref.read(recurringRepositoryProvider);
      final rule = widget.rule;
      if (rule == null) {
        await repository.addRule(
          kind: _kind,
          title: _title.text,
          amountMinor: amountMinor,
          accountId: _accountId!,
          categoryId: _categoryId!,
          dayOfMonth: _anyDay ? null : _dayOfMonth,
          remindDaysBefore: _remindDaysBefore,
          isActive: _isActive,
          note: _note.text,
        );
      } else {
        await repository.updateRule(
          id: rule.id,
          title: _title.text,
          amountMinor: amountMinor,
          accountId: _accountId!,
          categoryId: _categoryId!,
          dayOfMonth: _anyDay ? null : _dayOfMonth,
          remindDaysBefore: _remindDaysBefore,
          isActive: _isActive,
          note: _note.text,
        );
      }
      // A fixed-day rule gets a phone reminder; ask permission now
      // (only when he saves such a rule, never on app open).
      if (!_anyDay && _isActive) {
        try {
          await ref.read(recurringReminderServiceProvider).requestPermission();
        } catch (_) {
          // The dashboard still asks; a reminder problem is not fatal.
        }
      }
      refreshRecurringData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ErrorText.friendly(error, action: 'save the recurring rule'),
          ),
        ),
      );
    }
  }

  Future<void> _delete() async {
    final rule = widget.rule;
    if (rule == null || _saving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Delete "${rule.title}"?',
            '"${rule.title}" মুছে ফেলবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'The rule and its pending months will be removed, so the app '
                'will stop asking. Money already confirmed stays in your '
                'transactions and balances.\n\nThis cannot be undone.',
            'নিয়মটা আর এর বাকি মাসগুলো সরিয়ে ফেলা হবে, ফলে অ্যাপ আর '
                'জিজ্ঞেস করবে না। আগেই নিশ্চিত করা টাকা আপনার লেনদেন আর '
                'ব্যালেন্সে থেকে যাবে।\n\nএটি আর ফেরানো যাবে না।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Delete', 'মুছে ফেলুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await ref.read(recurringRepositoryProvider).deleteRule(rule.id);
      refreshRecurringData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            ErrorText.friendly(error, action: 'delete the recurring rule'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider);
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit recurring', 'নিয়মিত এডিট করুন')
              : context.tr('Add recurring', 'নিয়মিত যোগ করুন'),
        ),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete rule', 'নিয়ম মুছে ফেলুন'),
              onPressed: _saving ? null : _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (!_isEditing) ...[
                Text(
                  context.tr('Start from', 'এখান থেকে শুরু করুন'),
                  style: theme.textTheme.titleSmall,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.payments_outlined, size: 18),
                      label: Text(
                        context.tr('Salary (varies)', 'বেতন (বদলায়)'),
                      ),
                      onPressed: _saving
                          ? null
                          : () => _applyPreset(salary: true),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.home_outlined, size: 18),
                      label: Text(
                        context.tr('Room rent (10th)', 'রুম ভাড়া (10 তারিখ)'),
                      ),
                      onPressed: _saving
                          ? null
                          : () => _applyPreset(salary: false),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
              SegmentedButton<TransactionType>(
                segments: [
                  ButtonSegment(
                    value: TransactionType.income,
                    icon: const Icon(Icons.arrow_downward),
                    label: Text(context.tr('Income', 'আয়')),
                  ),
                  ButtonSegment(
                    value: TransactionType.expense,
                    icon: const Icon(Icons.arrow_upward),
                    label: Text(context.tr('Expense', 'খরচ')),
                  ),
                ],
                selected: {_kind},
                onSelectionChanged: _isEditing || _saving
                    ? null
                    : (selected) => setState(() {
                        _kind = selected.first;
                        _categoryId = null;
                      }),
              ),
              if (_isEditing)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr(
                      'Income/expense cannot change. Delete and re-add '
                          'the rule to change it.',
                      'আয়/খরচ বদলানো যাবে না। বদলাতে হলে নিয়মটা মুছে '
                          'আবার যোগ করুন।',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _title,
                enabled: !_saving,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: context.tr('Name', 'নাম'),
                  hintText: context.tr(
                    'Salary, Room rent, ...',
                    'বেতন, রুম ভাড়া, ...',
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? context.tr('Give it a name', 'একটা নাম দিন')
                    : null,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  context.tr(
                    'Amount varies / not known',
                    'টাকার পরিমাণ বদলায় / জানা নেই',
                  ),
                ),
                subtitle: Text(
                  context.tr(
                    'Like salary: the app asks each month and you enter '
                        'the real amount then.',
                    'বেতনের মতো: অ্যাপ প্রতি মাসে জিজ্ঞেস করবে, তখন '
                        'আসল টাকার পরিমাণটা আপনি লিখবেন।',
                  ),
                ),
                value: _amountVaries,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _amountVaries = value),
              ),
              if (!_amountVaries)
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
                    labelText: context.tr(
                      'Expected amount each month',
                      'প্রতি মাসে প্রত্যাশিত টাকার পরিমাণ',
                    ),
                    prefixText: '${AppConstants.defaultCurrency} ',
                    helperText: context.tr(
                      'Prefilled when you confirm; still editable then.',
                      'নিশ্চিত করার সময় আগে থেকে বসানো থাকবে; তখনো বদলানো যাবে।',
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  validator: Money.validateAmountText,
                ),
              const SizedBox(height: 16),
              Text(
                context.tr('When each month', 'প্রতি মাসে কখন'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(
                      context.tr('Any day (varies)', 'যেকোনো দিন (বদলায়)'),
                    ),
                    selected: _anyDay,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _anyDay = true),
                  ),
                  ChoiceChip(
                    label: Text(context.tr('Fixed day', 'নির্দিষ্ট দিন')),
                    selected: !_anyDay,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _anyDay = false),
                  ),
                ],
              ),
              if (_anyDay)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    context.tr(
                      'The app asks "expected this month?" — no date is '
                          'assumed, you enter the real date when it happens.',
                      'অ্যাপ জিজ্ঞেস করবে "এই মাসে আসার কথা?" — কোনো তারিখ '
                          'ধরে নেওয়া হয় না, ঘটলে আসল তারিখটা আপনি লিখবেন।',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('day-$_dayOfMonth'),
                        initialValue: _dayOfMonth,
                        decoration: InputDecoration(
                          labelText: context.tr('Day of month', 'মাসের তারিখ'),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          for (var day = 1; day <= 31; day++)
                            DropdownMenuItem(value: day, child: Text('$day')),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) =>
                                  setState(() => _dayOfMonth = value ?? 10),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        key: ValueKey('remind-$_remindDaysBefore'),
                        initialValue: _remindDaysBefore,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            'Remind before',
                            'আগে মনে করিয়ে দিন',
                          ),
                          border: const OutlineInputBorder(),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 0,
                            child: Text(context.tr('Same day', 'একই দিনে')),
                          ),
                          DropdownMenuItem(
                            value: 1,
                            child: Text(context.tr('1 day', '1 দিন আগে')),
                          ),
                          DropdownMenuItem(
                            value: 2,
                            child: Text(context.tr('2 days', '2 দিন আগে')),
                          ),
                          DropdownMenuItem(
                            value: 3,
                            child: Text(context.tr('3 days', '3 দিন আগে')),
                          ),
                          DropdownMenuItem(
                            value: 5,
                            child: Text(context.tr('5 days', '5 দিন আগে')),
                          ),
                          DropdownMenuItem(
                            value: 7,
                            child: Text(context.tr('7 days', '7 দিন আগে')),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) => setState(
                                () => _remindDaysBefore = value ?? 3,
                              ),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr(
                      'In a short month the due day moves to its last day '
                          '(day 31 in February becomes the 28th/29th).',
                      'ছোট মাসে নির্ধারিত দিনটা শেষ তারিখে সরে যাবে '
                          '(ফেব্রুয়ারিতে 31 তারিখ হয়ে যাবে 28/29)।',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              accounts.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    Text(ErrorText.friendly(error, action: 'load accounts')),
                data: (list) {
                  final rule = widget.rule;
                  final keepArchived =
                      rule != null &&
                      !list.any((item) => item.account.id == rule.accountId);
                  return DropdownButtonFormField<int>(
                    key: ValueKey('account-$_accountId-${list.length}'),
                    initialValue: _accountId,
                    hint: Text(
                      context.tr(
                        'Choose an account',
                        'একটি অ্যাকাউন্ট বেছে নিন',
                      ),
                    ),
                    decoration: InputDecoration(
                      labelText: _kind == TransactionType.income
                          ? context.tr(
                              'Usually received into',
                              'সাধারণত যে অ্যাকাউন্টে আসে',
                            )
                          : context.tr(
                              'Usually paid from',
                              'সাধারণত যে অ্যাকাউন্ট থেকে দেওয়া হয়',
                            ),
                      helperText: context.tr(
                        'You can change the account when you confirm.',
                        'নিশ্চিত করার সময় অ্যাকাউন্ট বদলাতে পারবেন।',
                      ),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      if (keepArchived)
                        DropdownMenuItem<int>(
                          value: rule.accountId,
                          child: Text(
                            context.tr(
                              '${rule.accountName ?? 'Account'} (archived)',
                              '${rule.accountName ?? 'অ্যাকাউন্ট'} (আর্কাইভ করা)',
                            ),
                          ),
                        ),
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
              if (_submitted && _accountId == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr('Choose an account', 'একটি অ্যাকাউন্ট বেছে নিন'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              Text(
                context.tr('Category', 'ক্যাটাগরি'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              categories.when(
                loading: () => const LinearProgressIndicator(),
                error: (error, _) =>
                    Text(ErrorText.friendly(error, action: 'load categories')),
                data: (list) {
                  final choices = [
                    for (final category in list)
                      if (category.kind == _kind) category,
                  ];
                  final rule = widget.rule;
                  final keepArchived =
                      rule != null &&
                      _categoryId == rule.categoryId &&
                      !choices.any((c) => c.id == rule.categoryId);
                  return Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      if (keepArchived)
                        ChoiceChip(
                          label: Text(
                            context.tr(
                              '${rule.categoryName ?? 'Category'} (archived)',
                              '${rule.categoryName ?? 'ক্যাটাগরি'} (আর্কাইভ করা)',
                            ),
                          ),
                          selected: true,
                          onSelected: null,
                        ),
                      for (final category in choices)
                        ChoiceChip(
                          label: Text(category.name),
                          selected: _categoryId == category.id,
                          onSelected: _saving
                              ? null
                              : (_) =>
                                    setState(() => _categoryId = category.id),
                        ),
                    ],
                  );
                },
              ),
              if (_submitted && _categoryId == null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.tr('Choose a category', 'একটি ক্যাটাগরি বেছে নিন'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _note,
                enabled: !_saving,
                decoration: InputDecoration(
                  labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Active', 'চালু')),
                subtitle: Text(
                  context.tr(
                    'Paused rules ask nothing until you resume them.',
                    'বন্ধ করা নিয়ম আবার চালু না করা পর্যন্ত কিছু জিজ্ঞেস করবে না।',
                  ),
                ),
                value: _isActive,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _isActive = value),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _isEditing
                            ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                            : context.tr('Save recurring', 'নিয়মিত সেভ করুন'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
