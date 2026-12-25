import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/transaction_repository.dart';
import '../../domain/account.dart';
import '../../domain/category.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/monthly_report_provider.dart';
import '../providers/category_provider.dart';
import '../providers/transaction_provider.dart';
import 'category_manage_screen.dart';

/// The form for recording income, an expense or a transfer.
class TransactionFormScreen extends ConsumerStatefulWidget {
  const TransactionFormScreen({super.key, this.transaction, this.initialType});

  final FinanceTransaction? transaction;

  /// For a NEW transaction: which tab to start on (ignored when editing).
  final TransactionType? initialType;

  @override
  ConsumerState<TransactionFormScreen> createState() =>
      _TransactionFormScreenState();
}

class _TransactionFormScreenState extends ConsumerState<TransactionFormScreen> {
  static const int _maxNoteLength = 200;

  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  TransactionType _type = TransactionType.expense;
  int? _accountId;
  int? _toAccountId;
  int? _categoryId;
  late DateTime _date;

  /// Becomes true after the first tap on Save, so the "choose an account"
  /// messages only appear once the user has tried to save.
  bool _submitted = false;
  bool _isSaving = false;

  bool get _isTransfer => _type == TransactionType.transfer;

  @override
  void initState() {
    super.initState();
    final existing = widget.transaction;
    final now = DateTime.now();
    _date = existing?.occurredOn ?? DateTime(now.year, now.month, now.day);
    if (existing == null && widget.initialType != null) {
      _type = widget.initialType!;
    }
    if (existing != null) {
      _type = existing.type;
      _accountId = existing.accountId;
      _toAccountId = existing.toAccountId;
      _categoryId = existing.categoryId;
      _amountController.text = Money.toPlainText(existing.amountMinor);
      _noteController.text = existing.note ?? '';
    }
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String? get _accountError {
    if (!_submitted || _accountId != null) return null;
    return _isTransfer
        ? 'Choose the account the money leaves'
        : 'Choose an account';
  }

  String? get _toAccountError {
    if (!_submitted || !_isTransfer || _toAccountId != null) return null;
    return 'Choose the account the money goes to';
  }

  String? get _categoryError {
    if (!_submitted || !_type.hasCategory || _categoryId != null) return null;
    return 'Choose a category';
  }

  String? _validateAmount(String? value) => Money.validateAmountText(value);

  void _changeType(TransactionType type) {
    setState(() {
      _type = type;
      // Categories belong to one type, and only a transfer has a destination.
      _categoryId = null;
      if (type != TransactionType.transfer) _toAccountId = null;
    });
  }

  /// Makes a new category of the current type and selects it.
  Future<void> _addCategory() async {
    final created = await addCategory(context, ref, _type);
    if (created != null && mounted) {
      setState(() => _categoryId = created.id);
    }
  }

  void _selectAccount(int id) {
    setState(() {
      _accountId = id;
      if (_toAccountId == id) _toAccountId = null;
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Ignore a second tap while the first save is still running.
    if (_isSaving) return;
    setState(() => _submitted = true);

    final formIsValid = _formKey.currentState!.validate();
    final choicesAreValid =
        _accountError == null &&
        _toAccountError == null &&
        _categoryError == null;
    if (!formIsValid || !choicesAreValid) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);

    try {
      final repository = ref.read(transactionRepositoryProvider);
      final amountMinor = Money.parseToMinor(_amountController.text)!;
      if (widget.transaction == null) {
        await repository.add(
          type: _type,
          amountMinor: amountMinor,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          date: _date,
          note: _noteController.text,
        );
      } else {
        await repository.update(
          id: widget.transaction!.id,
          type: _type,
          amountMinor: amountMinor,
          accountId: _accountId!,
          toAccountId: _toAccountId,
          categoryId: _categoryId,
          date: _date,
          note: _noteController.text,
        );
      }
      // Refresh the list, the account balances and the Finance total.
      ref.invalidate(transactionsProvider);
      ref.invalidate(accountsProvider);
      ref.invalidate(monthlyReportProvider);
      if (!mounted) return;
      context.pop();
    } on InvalidTransactionException catch (error) {
      _showError(error.message);
    } catch (error) {
      _showError(ErrorText.friendly(error, action: 'save the transaction'));
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _isSaving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.transaction == null ? 'Add transaction' : 'Edit transaction',
        ),
      ),
      body: SafeArea(
        child: accounts.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _LoadError(
            message: ErrorText.friendly(error, action: 'load accounts'),
            onRetry: () => ref.invalidate(accountsProvider),
          ),
          data: (accountList) => categories.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => _LoadError(
              message: ErrorText.friendly(error, action: 'load categories'),
              onRetry: () => ref.invalidate(categoriesProvider),
            ),
            data: (categoryList) => _buildForm(accountList, categoryList),
          ),
        ),
      ),
    );
  }

  Widget _buildForm(
    List<AccountWithBalance> accounts,
    List<Category> categories,
  ) {
    final theme = Theme.of(context);

    if (accounts.isEmpty) {
      return _NeedAccountMessage(onBack: () => context.pop());
    }

    final needsSecondAccount = _isTransfer && accounts.length < 2;
    final isFuture = AppDates.toDb(_date).compareTo(AppDates.today()) > 0;
    final locked = _isSaving;

    // When editing an old transaction whose account was archived later,
    // still show that account (marked "archived") so nothing looks missing.
    final existing = widget.transaction;
    final activeIds = {for (final item in accounts) item.account.id};
    final existingToId = existing?.toAccountId;
    final archivedChoices = <_Choice<int>>[
      if (existing != null && !activeIds.contains(existing.accountId))
        _Choice<int>(
          value: existing.accountId,
          label: '${existing.accountName} (archived)',
        ),
    ];
    final archivedToChoices = <_Choice<int>>[
      if (existing != null &&
          existingToId != null &&
          !activeIds.contains(existingToId))
        _Choice<int>(
          value: existingToId,
          label: '${existing.toAccountName ?? 'Account'} (archived)',
          enabled: existingToId != _accountId,
        ),
    ];

    final accountChoices = [
      for (final item in accounts)
        _Choice<int>(value: item.account.id, label: item.account.name),
      ...archivedChoices,
    ];
    final toAccountChoices = [
      for (final item in accounts)
        _Choice<int>(
          value: item.account.id,
          label: item.account.name,
          // The money cannot go to the account it leaves.
          enabled: item.account.id != _accountId,
        ),
      ...archivedToChoices,
    ];
    final categoryChoices = [
      for (final category in categories.where((c) => c.kind == _type))
        _Choice<int>(value: category.id, label: category.name),
    ];

    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<TransactionType>(
              showSelectedIcon: false,
              segments: [
                for (final type in TransactionType.values)
                  ButtonSegment<TransactionType>(
                    value: type,
                    icon: Icon(type.icon),
                    label: Text(type.label),
                  ),
              ],
              selected: {_type},
              onSelectionChanged: locked
                  ? null
                  : (selection) => _changeType(selection.first),
            ),
          ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _amountController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: const InputDecoration(
              labelText: 'Amount',
              prefixText: '${AppConstants.defaultCurrency} ',
              border: OutlineInputBorder(),
            ),
            validator: _validateAmount,
          ),
          const SizedBox(height: 24),
          _ChoiceGroup<int>(
            label: switch (_type) {
              TransactionType.income => 'Received in',
              TransactionType.expense => 'Paid from',
              TransactionType.transfer => 'From account',
            },
            choices: accountChoices,
            selected: _accountId,
            onSelected: locked ? null : _selectAccount,
            errorText: _accountError,
          ),
          if (_isTransfer) ...[
            const SizedBox(height: 24),
            _ChoiceGroup<int>(
              label: 'To account',
              choices: toAccountChoices,
              selected: _toAccountId,
              onSelected: locked
                  ? null
                  : (id) => setState(() => _toAccountId = id),
              errorText: _toAccountError,
            ),
            if (needsSecondAccount)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'A transfer needs at least 2 accounts. '
                  'Add another account first.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
          ] else ...[
            const SizedBox(height: 24),
            _ChoiceGroup<int>(
              label: 'Category',
              choices: categoryChoices,
              selected: _categoryId,
              onSelected: locked
                  ? null
                  : (id) => setState(() => _categoryId = id),
              errorText: _categoryError,
            ),
            Row(
              children: [
                TextButton.icon(
                  onPressed: locked ? null : _addCategory,
                  icon: const Icon(Icons.add),
                  label: const Text('New category'),
                ),
                TextButton.icon(
                  onPressed: locked
                      ? null
                      : () => context.push(
                          AppRoutes.categoryManage,
                          extra: _type,
                        ),
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Manage'),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          Text('Date', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: locked ? null : _pickDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(AppDates.display(_date)),
            ),
          ),
          if (isFuture)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'This is a future date. The transaction will not count in '
                'your balances until that day.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: FinanceColors.of(context).upcoming,
                ),
              ),
            ),
          const SizedBox(height: 24),
          TextFormField(
            controller: _noteController,
            enabled: !locked,
            maxLength: _maxNoteLength,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: (locked || needsSecondAccount) ? null : _save,
            child: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    widget.transaction == null
                        ? 'Save transaction'
                        : 'Save changes',
                  ),
          ),
        ],
      ),
    );
  }
}

/// One option in a [_ChoiceGroup].
class _Choice<T> {
  const _Choice({
    required this.value,
    required this.label,
    this.enabled = true,
  });

  final T value;
  final String label;
  final bool enabled;
}

/// A titled row of chips where exactly one can be selected.
class _ChoiceGroup<T> extends StatelessWidget {
  const _ChoiceGroup({
    required this.label,
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.errorText,
  });

  final String label;
  final List<_Choice<T>> choices;
  final T? selected;

  /// Null means the group is locked (for example while saving).
  final ValueChanged<T>? onSelected;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final callback = onSelected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final choice in choices)
              ChoiceChip(
                label: Text(choice.label),
                selected: choice.value == selected,
                onSelected: (callback == null || !choice.enabled)
                    ? null
                    : (_) => callback(choice.value),
              ),
          ],
        ),
        if (errorText != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              errorText!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
      ],
    );
  }
}

class _NeedAccountMessage extends StatelessWidget {
  const _NeedAccountMessage({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text('Add an account first', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'A transaction needs an account. Go back to Finance and tap '
              '"Add account".',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            OutlinedButton(onPressed: onBack, child: const Text('Go back')),
          ],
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
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
