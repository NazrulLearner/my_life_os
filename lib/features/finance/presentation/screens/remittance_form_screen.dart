import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/i18n/language_scope.dart';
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
      helpText: context.tr('Date sent', 'পাঠানোর তারিখ'),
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
      helpText: context.tr('Date received at home', 'বাড়িতে পাওয়ার তারিখ'),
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
      _accountError = _accountId == null
          ? context.tr(
              'Choose the account it left',
              'টাকা যে অ্যাকাউন্ট থেকে গেছে তা বেছে নিন',
            )
          : null;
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
      final message = context.tr(
        error is InvalidRemittanceException
            ? error.message
            : ErrorText.friendly(error, action: 'save the remittance'),
        'রেমিট্যান্সটি সেভ করা যায়নি। আবার চেষ্টা করুন।',
      );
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
        title: Text(
          dialogContext.tr(
            'Delete remittance to ${item.receiverName}?',
            '${item.receiverName}-কে পাঠানো রেমিট্যান্স মুছবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'This permanently deletes the remittance and its expense '
                'transaction of ${Money.format(item.totalOutMinor)} '
                '(sent + fee). The money will come back into the '
                '${item.accountName} balance. This cannot be undone. '
                'Tip: export a backup first (Settings > Backup).',
            'এতে রেমিট্যান্স এবং তার ${Money.format(item.totalOutMinor)} '
                '(পাঠানো + ফি) খরচের লেনদেন স্থায়ীভাবে মুছে যাবে। টাকাটা '
                '${item.accountName} ব্যালেন্সে ফিরে আসবে। এটা আর ফেরানো '
                'যাবে না। পরামর্শ: আগে ব্যাকআপ নিন (সেটিংস > ব্যাকআপ)।',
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
            child: Text(dialogContext.tr('Delete', 'মুছুন')),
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
      final message = context.tr(
        error is InvalidRemittanceException
            ? error.message
            : ErrorText.friendly(error, action: 'delete the remittance'),
        'রেমিট্যান্সটি মোছা যায়নি। আবার চেষ্টা করুন।',
      );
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
        title: Text(
          _isEditing
              ? context.tr('Edit remittance', 'রেমিট্যান্স বদলান')
              : context.tr('Add remittance', 'রেমিট্যান্স যোগ করুন'),
        ),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete remittance', 'রেমিট্যান্স মুছুন'),
              onPressed: _isSaving ? null : _confirmDelete,
            ),
        ],
      ),
      body: SafeArea(
        child: accounts.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => _LoadError(
            message: context.tr(
              ErrorText.friendly(error, action: 'load accounts'),
              'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
            ),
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
              Text(
                context.tr(
                  'Add an account first, so the money has somewhere '
                      'to leave from.',
                  'আগে একটি অ্যাকাউন্ট যোগ করুন, যাতে টাকা কোথাও থেকে '
                      'যেতে পারে।',
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => context.pop(),
                child: Text(context.tr('Go back', 'ফিরে যান')),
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
        (
          id: item.accountId,
          label: context.tr(
            '${item.accountName} (archived)',
            '${item.accountName} (আর্কাইভ করা)',
          ),
        ),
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
            decoration: InputDecoration(
              labelText: context.tr(
                'Sent to (receiver)',
                'যাকে পাঠানো হয়েছে (গ্রহীতা)',
              ),
              hintText: context.tr(
                'Who received the money at home?',
                'বাড়িতে কে টাকা পেয়েছে?',
              ),
              border: const OutlineInputBorder(),
            ),
            validator: (value) => (value ?? '').trim().isEmpty
                ? context.tr(
                    'Enter who you sent it to',
                    'কাকে পাঠিয়েছেন তা লিখুন',
                  )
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
            decoration: moneyDecoration(
              context.tr('Amount sent', 'পাঠানো পরিমাণ'),
              'QAR',
            ),
            validator: (value) =>
                _trAmountError(context, Money.validateAmountText(value)),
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
            decoration: moneyDecoration(
              context.tr('Fee (optional)', 'ফি (ঐচ্ছিক)'),
              'QAR',
            ),
            validator: (value) => _trAmountError(
              context,
              Money.validateAmountText(
                value,
                allowEmpty: true,
                allowZero: true,
              ),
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
            decoration: InputDecoration(
              labelText: context.tr(
                'Exchange rate (BDT for 1 QAR)',
                'বিনিময় রেট (1 QAR-এর জন্য BDT)',
              ),
              hintText: context.tr('For example 30.25', 'যেমন 30.25'),
              border: const OutlineInputBorder(),
            ),
            validator: (value) =>
                _trRateError(context, RemittanceMath.validateRateText(value)),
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
            decoration:
                moneyDecoration(
                  context.tr(
                    'Amount received at home',
                    'বাড়িতে পাওয়া পরিমাণ',
                  ),
                  'BDT',
                ).copyWith(
                  helperText: context.tr(
                    'Calculated from sent x rate. '
                        'Type over it if a different amount arrived.',
                    'পাঠানো × রেট দিয়ে হিসাব করা। '
                        'ভিন্ন পরিমাণ পৌঁছালে তার উপর লিখুন।',
                  ),
                ),
            validator: (value) =>
                _trAmountError(context, Money.validateAmountText(value)),
          ),
          const SizedBox(height: 24),
          _ChipGroup<int>(
            label: context.tr('Paid from account', 'যে অ্যাকাউন্ট থেকে দেওয়া'),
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
            label: context.tr('Method', 'মাধ্যম'),
            choices: [
              for (final method in RemittanceMethod.values)
                (id: method, label: _methodLabel(context, method)),
            ],
            selected: _method,
            onSelected: locked
                ? null
                : (method) => setState(() => _method = method),
          ),
          const SizedBox(height: 24),
          _ChipGroup<RemittanceStatus>(
            label: context.tr('Status', 'অবস্থা'),
            choices: [
              for (final status in RemittanceStatus.values)
                (id: status, label: _statusLabel(context, status)),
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
          Text(
            context.tr('Date sent', 'পাঠানোর তারিখ'),
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: locked ? null : _pickSentDate,
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(_dateLabel(context, _sentDate)),
            ),
          ),
          if (_status == RemittanceStatus.received) ...[
            const SizedBox(height: 20),
            Text(
              context.tr('Date received', 'পাওয়ার তারিখ'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                onPressed: locked ? null : _pickReceivedDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  _dateLabel(context, _receivedDate ?? DateTime.now()),
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          TextFormField(
            controller: _referenceController,
            enabled: !locked,
            decoration: InputDecoration(
              labelText: context.tr(
                'Reference / PIN (optional)',
                'রেফারেন্স / PIN (ঐচ্ছিক)',
              ),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 20),
          TextFormField(
            controller: _noteController,
            enabled: !locked,
            maxLines: 2,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
              border: const OutlineInputBorder(),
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
                : Text(
                    _isEditing
                        ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                        : context.tr('Save remittance', 'রেমিট্যান্স সেভ করুন'),
                  ),
          ),
          const SizedBox(height: 12),
          Text(
            context.tr(
              'Saving also records one expense (sent + fee) from the chosen '
                  'account, in the Remittance category, so your balance and '
                  'reports stay correct.',
              'সেভ করলে বেছে নেওয়া অ্যাকাউন্ট থেকে রেমিট্যান্স ক্যাটাগরিতে '
                  'একটি খরচও (পাঠানো + ফি) লেখা হবে, যাতে আপনার ব্যালেন্স ও '
                  'রিপোর্ট ঠিক থাকে।',
            ),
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
            FilledButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

String _methodLabel(BuildContext context, RemittanceMethod method) =>
    context.tr(method.label, switch (method) {
      RemittanceMethod.bank => 'ব্যাংক',
      RemittanceMethod.mobileBanking => 'মোবাইল ব্যাংকিং',
      RemittanceMethod.exchangeHouse => 'এক্সচেঞ্জ হাউস',
      RemittanceMethod.cash => 'নগদ / হাতে',
      RemittanceMethod.other => 'অন্য',
    });

String _statusLabel(BuildContext context, RemittanceStatus status) =>
    context.tr(status.label, switch (status) {
      RemittanceStatus.sent => 'পাঠানো হয়েছে',
      RemittanceStatus.received => 'পেয়েছে',
    });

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

/// Bangla for the rate validator messages from RemittanceMath (domain).
String? _trRateError(BuildContext context, String? message) => message == null
    ? null
    : context.tr(
        message,
        message.startsWith('Enter the')
            ? 'বিনিময় রেট দিন'
            : 'সঠিক রেট দিন, যেমন 30.25',
      );
