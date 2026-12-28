import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/account_repository.dart';
import '../../domain/account.dart';
import '../../domain/account_type.dart';
import '../providers/account_provider.dart';
import '../providers/finance_refresh.dart';
import '../widgets/finance_delete_actions.dart';

/// One form for both adding a new account and editing an existing one.
/// Pass [account] to edit; leave it out to add.
class AccountFormScreen extends ConsumerStatefulWidget {
  const AccountFormScreen({super.key, this.account});

  final Account? account;

  @override
  ConsumerState<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends ConsumerState<AccountFormScreen> {
  static const int _maxNameLength = 40;

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _openingBalanceController;
  late AccountType _type;

  bool _isSaving = false;

  /// The name (lower case) that the database said is already taken.
  String? _duplicateName;

  bool get _isEditing => widget.account != null;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _nameController = TextEditingController(text: account?.name ?? '');
    _openingBalanceController = TextEditingController(
      text: account == null
          ? ''
          : Money.toPlainText(account.openingBalanceMinor),
    );
    _type = account?.type ?? AccountType.cash;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _openingBalanceController.dispose();
    super.dispose();
  }

  /// Empty means 0.
  int get _openingBalanceMinor =>
      Money.parseToMinor(_openingBalanceController.text) ?? 0;

  String? _validateName(String? value) {
    final name = (value ?? '').trim();
    if (name.isEmpty) {
      return context.tr('Enter an account name', 'অ্যাকাউন্টের নাম দিন');
    }
    if (name.length > _maxNameLength) {
      return context.tr(
        'Use $_maxNameLength characters or fewer',
        'সর্বোচ্চ $_maxNameLengthটি অক্ষর ব্যবহার করুন',
      );
    }
    if (name.toLowerCase() == _duplicateName) {
      return context.tr(
        'An account called "$name" already exists',
        '"$name" নামে একটি অ্যাকাউন্ট আগেই আছে',
      );
    }
    return null;
  }

  String? _validateOpeningBalance(String? value) {
    // Optional: empty means 0, and 0 is allowed.
    return _trAmountError(
      context,
      Money.validateAmountText(value, allowEmpty: true, allowZero: true),
    );
  }

  Future<void> _save() async {
    // Ignore a second tap while the first save (or its dialog) is running.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;

    final name = _nameController.text.trim();
    final openingBalance = _openingBalanceMinor;
    final existing = widget.account;

    // Changing the opening balance changes the account's balance,
    // so ask first.
    if (existing != null && openingBalance != existing.openingBalanceMinor) {
      final confirmed = await _confirmOpeningBalanceChange(
        oldMinor: existing.openingBalanceMinor,
        newMinor: openingBalance,
      );
      if (!confirmed || !mounted) return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    final repository = ref.read(accountRepositoryProvider);

    try {
      if (existing == null) {
        await repository.add(
          name: name,
          type: _type,
          openingBalanceMinor: openingBalance,
        );
      } else {
        await repository.update(
          id: existing.id,
          name: name,
          type: _type,
          openingBalanceMinor: openingBalance,
        );
      }
      ref.invalidate(accountsProvider);
      if (!mounted) return;
      context.pop();
    } on DuplicateAccountNameException {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _duplicateName = name.toLowerCase();
      });
      _formKey.currentState!.validate();
    } catch (error) {
      _showSaveError(error, action: 'save the account');
    }
  }

  Future<bool> _confirmOpeningBalanceChange({
    required int oldMinor,
    required int newMinor,
  }) async {
    final difference = newMinor - oldMinor;
    final effect = difference > 0
        ? context.tr(
            'increase by ${Money.format(difference)}',
            '${Money.format(difference)} বেড়ে যাবে',
          )
        : context.tr(
            'decrease by ${Money.format(-difference)}',
            '${Money.format(-difference)} কমে যাবে',
          );

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Change opening balance?',
            'শুরুর ব্যালেন্স বদলাবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'Opening balance: ${Money.format(oldMinor)} to '
                '${Money.format(newMinor)}.\n\n'
                'This changes the calculated balance of this account. '
                'The balance will $effect.',
            'শুরুর ব্যালেন্স: ${Money.format(oldMinor)} থেকে '
                '${Money.format(newMinor)}।\n\n'
                'এতে এই অ্যাকাউন্টের হিসাব করা ব্যালেন্স বদলে যাবে। '
                'ব্যালেন্স $effect।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('Change balance', 'ব্যালেন্স বদলান')),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _archive() async {
    final account = widget.account!;

    if (_isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Archive "${account.name}"?',
            '"${account.name}" আর্কাইভ করবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'It will be hidden from your accounts list, and its balance will '
                'no longer be part of the total. '
                'Its transaction history is kept safely, and you can find it '
                'again under "Archived accounts" to unarchive or delete it.',
            'এটা অ্যাকাউন্টের তালিকা থেকে লুকানো থাকবে, আর এর ব্যালেন্স '
                'মোটের মধ্যে ধরা হবে না। '
                'এর লেনদেনের ইতিহাস নিরাপদে থাকবে, আর "আর্কাইভ করা '
                'অ্যাকাউন্ট"-এর নিচে আবার পেয়ে আর্কাইভ থেকে ফেরাতে বা '
                'মুছতে পারবেন।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('Archive', 'আর্কাইভ করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await ref.read(accountRepositoryProvider).archive(account.id);
      refreshAllFinanceData(ref);
      if (!mounted) return;
      context.pop();
    } catch (error) {
      _showSaveError(error, action: 'archive the account');
    }
  }

  Future<void> _delete() async {
    if (_isSaving) return;
    final deleted = await confirmAndDeleteAccount(
      context,
      ref,
      widget.account!,
    );
    if (deleted && mounted) context.pop();
  }

  void _showSaveError(Object error, {required String action}) {
    if (!mounted) return;
    setState(() => _isSaving = false);
    // Our own rule messages are already clear; show them as they are.
    final message = context.tr(
      error is AccountHasSetAsideMoneyException
          ? error.toString()
          : ErrorText.friendly(error, action: action),
      action == 'archive the account'
          ? 'অ্যাকাউন্টটি আর্কাইভ করা যায়নি। আবার চেষ্টা করুন।'
          : 'অ্যাকাউন্টটি সেভ করা যায়নি। আবার চেষ্টা করুন।',
    );
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit account', 'অ্যাকাউন্ট বদলান')
              : context.tr('Add account', 'অ্যাকাউন্ট যোগ করুন'),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_isSaving,
                textCapitalization: TextCapitalization.words,
                maxLength: _maxNameLength,
                decoration: InputDecoration(
                  labelText: context.tr('Account name', 'অ্যাকাউন্টের নাম'),
                  hintText: context.tr(
                    'For example: Wallet cash, QNB',
                    'যেমন: ওয়ালেটের নগদ, QNB',
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: _validateName,
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Type', 'ধরন'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in AccountType.all)
                    ChoiceChip(
                      avatar: Icon(type.icon, size: 18),
                      label: Text(
                        context.tr(type.label, switch (type.code) {
                          'cash' => 'নগদ',
                          'bank' => 'ব্যাংক',
                          'wallet' => 'ওয়ালেট',
                          _ => type.label,
                        }),
                      ),
                      selected: _type == type,
                      onSelected: _isSaving
                          ? null
                          : (_) => setState(() => _type = type),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _openingBalanceController,
                enabled: !_isSaving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Opening balance (optional)',
                    'শুরুর ব্যালেন্স (ঐচ্ছিক)',
                  ),
                  helperText: context.tr(
                    'Money in this account today. Leave empty for 0.',
                    'আজ এই অ্যাকাউন্টে থাকা টাকা। 0 হলে খালি রাখুন।',
                  ),
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                ),
                validator: _validateOpeningBalance,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _isEditing
                            ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                            : context.tr('Add account', 'অ্যাকাউন্ট যোগ করুন'),
                      ),
              ),
              if (_isEditing) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _archive,
                  icon: const Icon(Icons.archive_outlined),
                  label: Text(
                    context.tr('Archive account', 'অ্যাকাউন্ট আর্কাইভ করুন'),
                  ),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _isSaving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: Text(
                    context.tr(
                      'Delete account permanently',
                      'অ্যাকাউন্ট স্থায়ীভাবে মুছুন',
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Bangla for the amount validator messages from Money (core).
String? _trAmountError(BuildContext context, String? message) => message == null
    ? null
    : context.tr(message, switch (message) {
        'Enter an amount' => 'টাকার পরিমাণ দিন',
        'The amount must be greater than zero' => 'পরিমাণ শূন্যের বেশি হতে হবে',
        _ => 'সঠিক পরিমাণ দিন, যেমন 1250.50',
      });
