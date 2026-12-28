import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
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
      final message = context.tr(
        error is InvalidSavingsException
            ? error.message
            : ErrorText.friendly(error, action: 'save this change'),
        'এই পরিবর্তন সেভ করা যায়নি। আবার চেষ্টা করুন।',
      );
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
      appBar: AppBar(
        title: Text(
          _isRelease
              ? context.tr('Take money out', 'টাকা তুলে নিন')
              : context.tr('Add money', 'টাকা যোগ করুন'),
        ),
      ),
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
                    ? context.tr(
                        'The money goes back to the free money of the account '
                            'you choose.',
                        'টাকাটা আপনার বেছে নেওয়া অ্যাকাউন্টের খরচ করা যায় '
                            'এমন টাকায় ফিরে যাবে।',
                      )
                    : context.tr(
                        'This does not move any money. It reserves part of an '
                            "account's balance for this goal.",
                        'এতে টাকা কোথাও যায় না। এটা একটি অ্যাকাউন্টের '
                            'ব্যালেন্সের অংশ এই লক্ষ্যের জন্য আলাদা রাখে।',
                      ),
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Text(
                _isRelease
                    ? context.tr('Take it out of', 'যেখান থেকে তুলবেন')
                    : context.tr('From account', 'যে অ্যাকাউন্ট থেকে'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (_isRelease)
                _buildReleaseChoices(theme)
              else
                accounts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text(
                    context.tr(
                      ErrorText.friendly(error, action: 'load accounts'),
                      'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
                    ),
                  ),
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
                  labelText: context.tr('Amount', 'পরিমাণ'),
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                  suffixIcon: TextButton(
                    onPressed: _isSaving
                        ? null
                        : () => _useMax(_maxFor(accounts.value)),
                    child: Text(context.tr('Max', 'সর্বোচ্চ')),
                  ),
                ),
                validator: (value) =>
                    _trAmountError(context, Money.validateAmountText(value)),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(_dateLabel(context, _date)),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _noteController,
                enabled: !_isSaving,
                maxLength: 200,
                decoration: InputDecoration(
                  labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  border: const OutlineInputBorder(),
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
                    : Text(
                        _isRelease
                            ? context.tr('Take money out', 'টাকা তুলে নিন')
                            : context.tr('Set money aside', 'টাকা আলাদা রাখুন'),
                      ),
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
      return Text(
        context.tr('Add an account first.', 'আগে একটি অ্যাকাউন্ট যোগ করুন।'),
      );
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
                  context.tr(
                    '${item.account.name} · '
                        '${Money.format(item.availableMinor < 0 ? 0 : item.availableMinor)} free',
                    '${item.account.name} · '
                        '${Money.format(item.availableMinor < 0 ? 0 : item.availableMinor)} খরচ করা যাবে',
                  ),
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
      return Text(
        context.tr(
          'This goal has no money set aside.',
          'এই লক্ষ্যের জন্য টাকা আলাদা রাখা হয়নি।',
        ),
      );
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
                  context.tr(
                    '${item.accountName} · ${Money.format(item.savedMinor)} saved',
                    '${item.accountName} · ${Money.format(item.savedMinor)} জমেছে',
                  ),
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
        context.tr('Choose an account', 'একটি অ্যাকাউন্ট বেছে নিন'),
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.error,
        ),
      ),
    );
  }
}

/// Date with a Bangla month name in Bangla mode (Western digits stay).
String _dateLabel(BuildContext context, DateTime date) => context.tr(
  AppDates.display(date),
  '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
);

/// Bangla for the amount validator messages from Money (core).
String? _trAmountError(BuildContext context, String? message) => message == null
    ? null
    : context.tr(message, switch (message) {
        'Enter an amount' => 'টাকার পরিমাণ দিন',
        'The amount must be greater than zero' => 'পরিমাণ শূন্যের বেশি হতে হবে',
        _ => 'সঠিক পরিমাণ দিন, যেমন 1250.50',
      });
