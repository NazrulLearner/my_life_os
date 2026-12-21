import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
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
        _title.text = 'Salary';
        _amountVaries = true;
        _amount.clear();
        _anyDay = true;
        _categoryId = _categoryIdNamed('Salary', TransactionType.income);
      } else {
        _kind = TransactionType.expense;
        _title.text = 'Room rent';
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
        title: Text('Delete "${rule.title}"?'),
        content: const Text(
          'The rule and its pending months will be removed, so the app '
          'will stop asking. Money already confirmed stays in your '
          'transactions and balances.\n\nThis cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Delete'),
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
        title: Text(_isEditing ? 'Edit recurring' : 'Add recurring'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete rule',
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
                Text('Start from', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ActionChip(
                      avatar: const Icon(Icons.payments_outlined, size: 18),
                      label: const Text('Salary (varies)'),
                      onPressed: _saving
                          ? null
                          : () => _applyPreset(salary: true),
                    ),
                    ActionChip(
                      avatar: const Icon(Icons.home_outlined, size: 18),
                      label: const Text('Room rent (10th)'),
                      onPressed: _saving
                          ? null
                          : () => _applyPreset(salary: false),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
              ],
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: TransactionType.income,
                    icon: Icon(Icons.arrow_downward),
                    label: Text('Income'),
                  ),
                  ButtonSegment(
                    value: TransactionType.expense,
                    icon: Icon(Icons.arrow_upward),
                    label: Text('Expense'),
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
                    'Income/expense cannot change. Delete and re-add '
                    'the rule to change it.',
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
                decoration: const InputDecoration(
                  labelText: 'Name',
                  hintText: 'Salary, Room rent, ...',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Give it a name' : null,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Amount varies / not known'),
                subtitle: const Text(
                  'Like salary: the app asks each month and you enter '
                  'the real amount then.',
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
                    labelText: 'Expected amount each month',
                    prefixText: '${AppConstants.defaultCurrency} ',
                    helperText:
                        'Prefilled when you confirm; still editable then.',
                    border: const OutlineInputBorder(),
                  ),
                  validator: Money.validateAmountText,
                ),
              const SizedBox(height: 16),
              Text('When each month', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('Any day (varies)'),
                    selected: _anyDay,
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _anyDay = true),
                  ),
                  ChoiceChip(
                    label: const Text('Fixed day'),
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
                    'The app asks "expected this month?" — no date is '
                    'assumed, you enter the real date when it happens.',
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
                        decoration: const InputDecoration(
                          labelText: 'Day of month',
                          border: OutlineInputBorder(),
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
                        decoration: const InputDecoration(
                          labelText: 'Remind before',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('Same day')),
                          DropdownMenuItem(value: 1, child: Text('1 day')),
                          DropdownMenuItem(value: 2, child: Text('2 days')),
                          DropdownMenuItem(value: 3, child: Text('3 days')),
                          DropdownMenuItem(value: 5, child: Text('5 days')),
                          DropdownMenuItem(value: 7, child: Text('7 days')),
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
                    'In a short month the due day moves to its last day '
                    '(day 31 in February becomes the 28th/29th).',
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
                    hint: const Text('Choose an account'),
                    decoration: InputDecoration(
                      labelText: _kind == TransactionType.income
                          ? 'Usually received into'
                          : 'Usually paid from',
                      helperText:
                          'You can change the account when you confirm.',
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      if (keepArchived)
                        DropdownMenuItem<int>(
                          value: rule.accountId,
                          child: Text(
                            '${rule.accountName ?? 'Account'} (archived)',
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
                    'Choose an account',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 20),
              Text('Category', style: theme.textTheme.titleSmall),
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
                            '${rule.categoryName ?? 'Category'} (archived)',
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
                    'Choose a category',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _note,
                enabled: !_saving,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active'),
                subtitle: const Text(
                  'Paused rules ask nothing until you resume them.',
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
                    : Text(_isEditing ? 'Save changes' : 'Save recurring'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
