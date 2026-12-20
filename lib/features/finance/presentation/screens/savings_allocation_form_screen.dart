import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/savings_repository.dart';
import '../../domain/account.dart';
import '../../domain/savings_goal.dart';
import '../providers/account_provider.dart';
import '../providers/savings_provider.dart';

/// What the form needs: the goal, and whether money goes IN or OUT.
/// [savedByAccount] is only used when taking money out.
class AllocationFormArgs {
  const AllocationFormArgs({
    required this.goal,
    required this.isRelease,
    this.savedByAccount = const [],
  });

  final SavingsGoal goal;
  final bool isRelease;
  final List<GoalAccountSaved> savedByAccount;
}

/// Set money aside for a goal, or take it out again.
/// Nothing is moved between accounts: the money stays inside the account.
class SavingsAllocationFormScreen extends ConsumerStatefulWidget {
  const SavingsAllocationFormScreen({super.key, required this.args});

  final AllocationFormArgs args;

  @override
  ConsumerState<SavingsAllocationFormScreen> createState() =>
      _SavingsAllocationFormScreenState();
}

class _SavingsAllocationFormScreenState
    extends ConsumerState<SavingsAllocationFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _submitted = false;
  bool _isSaving = false;

  bool get _isRelease => widget.args.isRelease;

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
      // Only today or earlier: an allocation is a fact, not a plan.
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (picked != null) setState(() => _date = picked);
  }

  /// "Max" button: the most that can be set aside / taken out in the chosen
  /// account.
  void _useMax(int maxMinor) {
    if (maxMinor <= 0) return;
    _amountController.text = Money.toPlainText(maxMinor);
  }

  Future<void> _save() async {
    // Ignore a second tap while the first save is still running.
    if (_isSaving) return;
    setState(() => _submitted = true);
    final formOk = _formKey.currentState!.validate();
    final accountId = _accountId;
    if (!formOk || accountId == null) return;
    final amount = Money.parseToMinor(_amountController.text);
    if (amount == null || amount <= 0) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(savingsRepositoryProvider);
      final goalId = widget.args.goal.id;
      final date = AppDates.toDb(_date);
      if (_isRelease) {
        await repository.release(
          goalId: goalId,
          accountId: accountId,
          amountMinor: amount,
          occurredOn: date,
          note: _noteController.text,
        );
      } else {
        await repository.setAside(
          goalId: goalId,
          accountId: accountId,
          amountMinor: amount,
          occurredOn: date,
          note: _noteController.text,
        );
      }
      invalidateSavingsData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is InvalidSavingsException
          ? error.message
          : ErrorText.friendly(error, action: 'save this change');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final goal = widget.args.goal;
    final accounts = ref.watch(accountsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(_isRelease ? 'Take money out' : 'Add money')),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(goal.name, style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                _isRelease
                    ? 'The money goes back to the free money of the account '
                          'you choose.'
                    : 'This does not move any money. It reserves part of an '
                          "account's balance for this goal.",
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Text(
                _isRelease ? 'Take it out of' : 'From account',
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (_isRelease)
                _buildReleaseChoices(theme)
              else
                accounts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) =>
                      Text(ErrorText.friendly(error, action: 'load accounts')),
                  data: (list) => _buildAccountChoices(theme, list),
                ),
              const SizedBox(height: 16),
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
                  labelText: 'Amount',
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                  suffixIcon: TextButton(
                    onPressed: _isSaving
                        ? null
                        : () => _useMax(_maxFor(accounts.value)),
                    child: const Text('Max'),
                  ),
                ),
                validator: Money.validateAmountText,
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(AppDates.display(_date)),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _noteController,
                enabled: !_isSaving,
                maxLength: 200,
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(_isRelease ? 'Take money out' : 'Set money aside'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The largest amount allowed for the chosen account (0 if none chosen).
  int _maxFor(List<AccountWithBalance>? accounts) {
    final id = _accountId;
    if (id == null) return 0;
    if (_isRelease) {
      for (final item in widget.args.savedByAccount) {
        if (item.accountId == id) return item.savedMinor;
      }
      return 0;
    }
    for (final item in accounts ?? const <AccountWithBalance>[]) {
      if (item.account.id == id) {
        return item.availableMinor < 0 ? 0 : item.availableMinor;
      }
    }
    return 0;
  }

  Widget _buildAccountChoices(ThemeData theme, List<AccountWithBalance> list) {
    if (list.isEmpty) {
      return const Text('Add an account first.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final item in list)
              ChoiceChip(
                label: Text(
                  '${item.account.name} · '
                  '${Money.format(item.availableMinor < 0 ? 0 : item.availableMinor)} free',
                ),
                selected: _accountId == item.account.id,
                // An account with nothing free cannot receive more.
                onSelected: (_isSaving || item.availableMinor <= 0)
                    ? null
                    : (_) => setState(() => _accountId = item.account.id),
              ),
          ],
        ),
        _accountError(theme),
      ],
    );
  }

  Widget _buildReleaseChoices(ThemeData theme) {
    final saved = widget.args.savedByAccount;
    if (saved.isEmpty) {
      return const Text('This goal has no money set aside.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final item in saved)
              ChoiceChip(
                label: Text(
                  '${item.accountName} · ${Money.format(item.savedMinor)} saved',
                ),
                selected: _accountId == item.accountId,
                onSelected: _isSaving
                    ? null
                    : (_) => setState(() => _accountId = item.accountId),
              ),
          ],
        ),
        _accountError(theme),
      ],
    );
  }

  Widget _accountError(ThemeData theme) {
    if (!_submitted || _accountId != null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        'Choose an account',
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}
