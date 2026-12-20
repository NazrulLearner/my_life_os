import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/remittance_repository.dart';
import '../../domain/account.dart';
import '../../domain/remittance.dart';
import '../../domain/remittance_math.dart';
import '../providers/account_provider.dart';
import '../providers/finance_refresh.dart';
import '../providers/remittance_provider.dart';

/// Add a remittance, or edit one.
///
/// The received amount (BDT) is calculated from amount sent x rate as
/// you type, but it can be typed over: the amount that actually arrives
/// at home is the truth, and that is what gets saved.
class RemittanceFormScreen extends ConsumerStatefulWidget {
  const RemittanceFormScreen({super.key, this.remittance});

  final Remittance? remittance;

  @override
  ConsumerState<RemittanceFormScreen> createState() =>
      _RemittanceFormScreenState();
}

class _RemittanceFormScreenState extends ConsumerState<RemittanceFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _receiverController;
  late final TextEditingController _sentController;
  late final TextEditingController _feeController;
  late final TextEditingController _rateController;
  late final TextEditingController _receivedController;
  late final TextEditingController _referenceController;
  late final TextEditingController _noteController;

  RemittanceMethod _method = RemittanceMethod.exchangeHouse;
  RemittanceStatus _status = RemittanceStatus.sent;
  int? _accountId;
  DateTime _sentDate = DateTime.now();
  DateTime? _receivedDate;
  bool _isSaving = false;
  String? _accountError;

  /// The last received amount WE calculated. While the box still holds
  /// this value, changing sent/rate recalculates it. Once the person
  /// types their own amount, we stop overwriting it.
  String? _lastAutoReceived;

  bool get _isEditing => widget.remittance != null;

  @override
  void initState() {
    super.initState();
    final item = widget.remittance;
    _receiverController = TextEditingController(text: item?.receiverName ?? '');
    _sentController = TextEditingController(
      text: item == null ? '' : Money.toPlainText(item.amountSentMinor),
    );
    _feeController = TextEditingController(
      text: item == null ? '' : Money.toPlainText(item.feeMinor),
    );
    _rateController = TextEditingController(
      text: item == null
          ? ''
          : RemittanceMath.rateToPlainText(item.exchangeRateMicro),
    );
    _receivedController = TextEditingController(
      text: item == null ? '' : Money.toPlainText(item.amountReceivedMinor),
    );
    _referenceController = TextEditingController(text: item?.reference ?? '');
    _noteController = TextEditingController(text: item?.note ?? '');
    if (item != null) {
      _method = item.method;
      _status = item.status;
      _accountId = item.accountId;
      _sentDate = AppDates.fromDb(item.sentOn);
      _receivedDate = item.receivedOn == null
          ? null
          : AppDates.fromDb(item.receivedOn!);
      // The saved received amount may have been typed over by hand, so
      // do not recalculate it away when the form opens.
      _lastAutoReceived = null;
    }
  }

  @override
  void dispose() {
    _receiverController.dispose();
    _sentController.dispose();
    _feeController.dispose();
    _rateController.dispose();
    _receivedController.dispose();
    _referenceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Recalculates the received amount, unless the person typed their own.
  void _recalculateReceived() {
    final current = _receivedController.text.trim();
    if (current.isNotEmpty && current != _lastAutoReceived) return;
    final sent = Money.parseToMinor(_sentController.text);
    final rate = RemittanceMath.parseRateToMicro(_rateController.text);
    if (sent == null || sent <= 0 || rate == null) return;
    final received = RemittanceMath.receivedMinorFor(
      amountSentMinor: sent,
      rateMicro: rate,
    );
    final text = Money.toPlainText(received);
    _lastAutoReceived = text;
    _receivedController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _pickSentDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _sentDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Date sent',
    );
    if (picked != null) {
      setState(() {
        _sentDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _pickReceivedDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _receivedDate ?? DateTime(now.year, now.month, now.day),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'Date received at home',
    );
    if (picked != null) {
      setState(() {
        _receivedDate = DateTime(picked.year, picked.month, picked.day);
      });
    }
  }

  Future<void> _save() async {
    if (_isSaving) return;
    final formIsValid = _formKey.currentState!.validate();
    setState(() {
      _accountError = _accountId == null ? 'Choose the account it left' : null;
    });
    if (!formIsValid || _accountError != null) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(remittanceRepositoryProvider);
      final sentOn = AppDates.toDb(_sentDate);
      final receivedOn = _status == RemittanceStatus.received
          ? AppDates.toDb(_receivedDate ?? DateTime.now())
          : null;
      final feeText = _feeController.text.trim();
      final args = (
        receiverName: _receiverController.text,
        amountSentMinor: Money.parseToMinor(_sentController.text)!,
        feeMinor: feeText.isEmpty ? 0 : Money.parseToMinor(feeText)!,
        exchangeRateMicro: RemittanceMath.parseRateToMicro(
          _rateController.text,
        )!,
        amountReceivedMinor: Money.parseToMinor(_receivedController.text)!,
        method: _method,
        status: _status,
        sentOn: sentOn,
        receivedOn: receivedOn,
        reference: _referenceController.text,
        note: _noteController.text,
        accountId: _accountId!,
      );
      final item = widget.remittance;
      if (item == null) {
        await repository.add(
          receiverName: args.receiverName,
          amountSentMinor: args.amountSentMinor,
          feeMinor: args.feeMinor,
          exchangeRateMicro: args.exchangeRateMicro,
          amountReceivedMinor: args.amountReceivedMinor,
          method: args.method,
          status: args.status,
          sentOn: args.sentOn,
          receivedOn: args.receivedOn,
          reference: args.reference,
          note: args.note,
          accountId: args.accountId,
        );
      } else {
        await repository.update(
          id: item.id,
          receiverName: args.receiverName,
          amountSentMinor: args.amountSentMinor,
          feeMinor: args.feeMinor,
          exchangeRateMicro: args.exchangeRateMicro,
          amountReceivedMinor: args.amountReceivedMinor,
          method: args.method,
          status: args.status,
          sentOn: args.sentOn,
          receivedOn: args.receivedOn,
          reference: args.reference,
          note: args.note,
          accountId: args.accountId,
        );
      }
      refreshAllFinanceData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is InvalidRemittanceException
          ? error.message
          : ErrorText.friendly(error, action: 'save the remittance');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _confirmDelete() async {
    final item = widget.remittance;
    if (item == null || _isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete remittance to ${item.receiverName}?'),
        content: Text(
          'This permanently deletes the remittance and its expense '
          'transaction of ${Money.format(item.totalOutMinor)} '
          '(sent + fee). The money will come back into the '
          '${item.accountName} balance. This cannot be undone. '
          'Tip: export a backup first (Settings > Backup).',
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
    setState(() => _isSaving = true);
    try {
      await ref.read(remittanceRepositoryProvider).delete(item.id);
      refreshAllFinanceData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = error is InvalidRemittanceException
          ? error.message
          : ErrorText.friendly(error, action: 'delete the remittance');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final pastReceivers = ref.watch(pastReceiversProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit remittance' : 'Add remittance'),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete remittance',
              onPressed: _isSaving ? null : _confirmDelete,
            ),
        ],
      ),
      body: SafeArea(
        child: accounts.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _LoadError(
            message: ErrorText.friendly(error, action: 'load accounts'),
            onRetry: () => ref.invalidate(accountsProvider),
          ),
          data: (accountList) =>
              _buildForm(accountList, pastReceivers.value ?? const []),
        ),
      ),
    );
  }

  Widget _buildForm(
    List<AccountWithBalance> accounts,
    List<String> pastReceivers,
  ) {
    final theme = Theme.of(context);
    final locked = _isSaving;
    final item = widget.remittance;

    if (accounts.isEmpty && item == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Add an account first, so the money has somewhere '
                'to leave from.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.pop(),
                child: const Text('Go back'),
              ),
            ],
          ),
        ),
      );
    }

    // Editing an old remittance whose account was archived later: still
    // show that account (marked "archived") so nothing looks missing.
    final activeIds = {for (final entry in accounts) entry.account.id};
    final accountChoices = <({int id, String label})>[
      for (final entry in accounts)
        (id: entry.account.id, label: entry.account.name),
      if (item != null && !activeIds.contains(item.accountId))
        (id: item.accountId, label: '${item.accountName} (archived)'),
    ];

    InputDecoration moneyDecoration(String label, String currency) {
      return InputDecoration(
        labelText: label,
        prefixText: '$currency ',
        border: const OutlineInputBorder(),
      );
    }

    return Form(
      key: _formKey,
      autovalidateMode: AutovalidateMode.onUserInteraction,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: _receiverController,
            enabled: !locked,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Sent to (receiver)',
              hintText: 'Who received the money at home?',
              border: OutlineInputBorder(),
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? 'Enter who you sent it to'
                : null,
          ),
          if (pastReceivers.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in pastReceivers.take(6))
                  ActionChip(
                    label: Text(name),
                    onPressed: locked
                        ? null
                        : () => setState(() => _receiverController.text = name),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          TextFormField(
            controller: _sentController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: moneyDecoration('Amount sent', 'QAR'),
            validator: (value) => Money.validateAmountText(value),
            onChanged: (_) => _recalculateReceived(),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _feeController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: moneyDecoration('Fee (optional)', 'QAR'),
            validator: (value) => Money.validateAmountText(
              value,
              allowEmpty: true,
              allowZero: true,
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _rateController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
            ],
            decoration: const InputDecoration(
              labelText: 'Exchange rate (BDT for 1 QAR)',
              hintText: 'For example 30.25',
              border: OutlineInputBorder(),
            ),
            validator: RemittanceMath.validateRateText,
            onChanged: (_) => _recalculateReceived(),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _receivedController,
            enabled: !locked,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
            ],
            decoration: moneyDecoration('Amount received at home', 'BDT')
                .copyWith(
                  helperText:
                      'Calculated from sent x rate. '
                      'Type over it if a different amount arrived.',
                ),
            validator: (value) => Money.validateAmountText(value),
          ),
          const SizedBox(height: 24),
          _ChipGroup<int>(
            label: 'Paid from account',
            choices: accountChoices,
            selected: _accountId,
            onSelected: locked
                ? null
                : (id) => setState(() {
                    _accountId = id;
                    _accountError = null;
                  }),
            errorText: _accountError,
          ),
          const SizedBox(height: 24),
          _ChipGroup<RemittanceMethod>(
            label: 'Method',
            choices: [
              for (final method in RemittanceMethod.values)
                (id: method, label: method.label),
            ],
            selected: _method,
            onSelected: locked
                ? null
                : (method) => setState(() => _method = method),
          ),
          const SizedBox(height: 24),
          _ChipGroup<RemittanceStatus>(
            label: 'Status',
            choices: [
              for (final status in RemittanceStatus.values)
                (id: status, label: status.label),
            ],
            selected: _status,
            onSelected: locked
                ? null
                : (status) => setState(() {
                    _status = status;
                    if (status == RemittanceStatus.received &&
                        _receivedDate == null) {
                      final now = DateTime.now();
                      _receivedDate = DateTime(now.year, now.month, now.day);
                    }
                  }),
          ),
          const SizedBox(height: 24),
          Text('Date sent', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: locked ? null : _pickSentDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(AppDates.display(_sentDate)),
            ),
          ),
          if (_status == RemittanceStatus.received) ...[
            const SizedBox(height: 20),
            Text('Date received', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: locked ? null : _pickReceivedDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(AppDates.display(_receivedDate ?? DateTime.now())),
              ),
            ),
          ],
          const SizedBox(height: 20),
          TextFormField(
            controller: _referenceController,
            enabled: !locked,
            decoration: const InputDecoration(
              labelText: 'Reference / PIN (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _noteController,
            enabled: !locked,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: locked ? null : _save,
            child: _isSaving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_isEditing ? 'Save changes' : 'Save remittance'),
          ),
          const SizedBox(height: 12),
          Text(
            'Saving also records one expense (sent + fee) from the chosen '
            'account, in the Remittance category, so your balance and '
            'reports stay correct.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// A labelled row of choice chips, like the account/category pickers in
/// the transaction form.
class _ChipGroup<T> extends StatelessWidget {
  const _ChipGroup({
    required this.label,
    required this.choices,
    required this.selected,
    required this.onSelected,
    this.errorText,
  });

  final String label;
  final List<({T id, String label})> choices;
  final T? selected;
  final ValueChanged<T>? onSelected;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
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
                selected: choice.id == selected,
                onSelected: onSelected == null
                    ? null
                    : (_) => onSelected!(choice.id),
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

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
