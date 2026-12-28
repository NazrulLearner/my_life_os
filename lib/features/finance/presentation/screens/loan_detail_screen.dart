import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/loan_repository.dart';
import '../../domain/loan.dart';
import '../providers/account_provider.dart';
import '../providers/finance_refresh.dart';
import '../providers/loan_provider.dart';

/// One Dena-Paona loan: remaining amount, payment history, and
/// add-payment. Deleting the loan or a payment reverses its
/// balance transaction exactly.
class LoanDetailScreen extends ConsumerWidget {
  const LoanDetailScreen({super.key, required this.loanId});

  final int loanId;

  Future<void> _edit(BuildContext context, WidgetRef ref, Loan loan) async {
    await context.push(AppRoutes.loanForm, extra: loan);
    if (context.mounted) refreshAllFinanceData(ref);
  }

  Future<void> _addPayment(
    BuildContext context,
    WidgetRef ref,
    Loan loan,
  ) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _AddPaymentSheet(loan: loan),
    );
    if (saved == true && context.mounted) {
      refreshAllFinanceData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Payment saved', 'ফেরত সেভ হয়েছে'))),
      );
    }
  }

  Future<void> _confirmDeleteLoan(
    BuildContext context,
    WidgetRef ref,
    Loan loan,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this loan?', 'এই দেনা-পাওনা মুছবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            'This permanently deletes the '
                '${Money.format(loan.amountMinor, currency: loan.currencyCode)} '
                'loan with ${loan.personName}'
                '${loan.paymentCount > 0 ? ' and its ${loan.paymentCount} payment(s)' : ''}. '
                'Account balances will return to what they would have '
                'been without it. This cannot be undone. '
                'Tip: export a backup first (Settings > Backup).',
            '${loan.personName}-এর সঙ্গে '
                '${Money.format(loan.amountMinor, currency: loan.currencyCode)}-এর '
                'দেনা-পাওনা${loan.paymentCount > 0 ? ' এবং তার ${loan.paymentCount}টি ফেরত' : ''} '
                'স্থায়ীভাবে মুছে যাবে। অ্যাকাউন্টের ব্যালেন্স আগের মতো '
                'হয়ে যাবে। এটা আর ফেরানো যাবে না। '
                'পরামর্শ: আগে ব্যাকআপ নিন (সেটিংস > ব্যাকআপ)।',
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
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(loanRepositoryProvider).deleteLoan(loan.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Loan deleted', 'দেনা-পাওনা মুছে গেছে')),
        ),
      );
      context.pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidLoanException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the loan'),
              'দেনা-পাওনা মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _confirmDeletePayment(
    BuildContext context,
    WidgetRef ref,
    Loan loan,
    LoanPayment payment,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this payment?', 'এই ফেরত মুছবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            'The payment of '
                '${Money.format(payment.amountMinor, currency: loan.currencyCode)} '
                'on ${AppDates.display(AppDates.fromDb(payment.paidOn))} '
                'will be deleted, the remaining amount will grow back, '
                'and the ${payment.accountName} balance will reverse.',
            '${AppDates.display(AppDates.fromDb(payment.paidOn))} তারিখের '
                '${Money.format(payment.amountMinor, currency: loan.currencyCode)} '
                'ফেরত মুছে যাবে, বাকি আবার বেড়ে যাবে, এবং '
                '${payment.accountName} ব্যালেন্স উল্টে যাবে।',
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
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(loanRepositoryProvider).deletePayment(payment.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Payment deleted', 'ফেরত মুছে গেছে')),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidLoanException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the payment'),
              'ফেরত মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(loanDetailProvider(loanId));
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Dena-Paona', 'দেনা-পাওনা'))),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load the loan'),
                    'দেনা-পাওনা লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(loanDetailProvider(loanId)),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          if (data == null) {
            return Center(
              child: Text(
                context.tr(
                  'This loan no longer exists.',
                  'এই দেনা-পাওনা আর নেই।',
                ),
              ),
            );
          }
          final loan = data.loan;
          final today = AppDates.today();
          final theme = Theme.of(context);
          final colors = FinanceColors.of(context);
          final gave = loan.kind == LoanKind.gave;
          final overdue = loan.isOverdue(today);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          CircleAvatar(
                            backgroundColor:
                                (gave ? colors.income : colors.expense)
                                    .withValues(alpha: 0.14),
                            foregroundColor: gave
                                ? colors.income
                                : colors.expense,
                            child: Icon(
                              gave ? Icons.north_east : Icons.south_west,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  loan.personName,
                                  style: theme.textTheme.titleLarge,
                                ),
                                Text(
                                  gave
                                      ? context.tr(
                                          'Paona — I gave',
                                          'পাওনা — আমি দিয়েছি',
                                        )
                                      : context.tr(
                                          'Dena — I took',
                                          'দেনা — আমি নিয়েছি',
                                        ),
                                  style: theme.textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          if (loan.isSettled)
                            Chip(
                              avatar: const Icon(Icons.check, size: 16),
                              label: Text(context.tr('Settled', 'শোধ হয়েছে')),
                            )
                          else if (overdue)
                            Chip(
                              avatar: const Icon(
                                Icons.warning_amber_outlined,
                                size: 16,
                              ),
                              label: Text(
                                context.tr('Overdue', 'সময় পার হয়েছে'),
                              ),
                              backgroundColor: theme.colorScheme.errorContainer,
                              labelStyle: TextStyle(
                                color: theme.colorScheme.onErrorContainer,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      Text(
                        context.tr('Remaining', 'বাকি'),
                        style: theme.textTheme.labelMedium,
                      ),
                      Text(
                        Money.format(
                          loan.remainingMinor,
                          currency: loan.currencyCode,
                        ),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: overdue ? theme.colorScheme.error : null,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: loan.settledFraction,
                        minHeight: 8,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      const SizedBox(height: 12),
                      _row(
                        context,
                        context.tr('Total', 'মোট'),
                        Money.format(
                          loan.amountMinor,
                          currency: loan.currencyCode,
                        ),
                      ),
                      _row(
                        context,
                        context.tr('Paid back so far', 'এখন পর্যন্ত ফেরত'),
                        Money.format(
                          loan.paidMinor,
                          currency: loan.currencyCode,
                        ),
                      ),
                      _row(
                        context,
                        context.tr('Date', 'তারিখ'),
                        AppDates.display(AppDates.fromDb(loan.occurredOn)),
                      ),
                      _row(
                        context,
                        context.tr('Account', 'অ্যাকাউন্ট'),
                        loan.accountName,
                      ),
                      if (loan.dueOn != null)
                        _row(
                          context,
                          context.tr('Due date', 'ফেরতের শেষ তারিখ'),
                          AppDates.display(AppDates.fromDb(loan.dueOn!)),
                          valueColor: overdue ? theme.colorScheme.error : null,
                        ),
                      if (loan.note != null && loan.note!.isNotEmpty)
                        _row(context, context.tr('Note', 'নোট'), loan.note!),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _edit(context, ref, loan),
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(context.tr('Edit', 'বদলান')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _confirmDeleteLoan(context, ref, loan),
                      icon: const Icon(Icons.delete_outline),
                      label: Text(context.tr('Delete', 'মুছুন')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                context.tr('Payments', 'ফেরতের হিসাব'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              if (data.payments.isEmpty)
                Text(
                  context.tr(
                    'No payment yet. When money comes back (or you pay '
                        'back), add it here — part payments are fine.',
                    'এখনো কোনো ফেরত নেই। টাকা ফেরত এলে (বা আপনি ফেরত '
                        'দিলে) এখানে যোগ করুন — আংশিক ফেরতও চলবে।',
                  ),
                )
              else
                for (final payment in data.payments) ...[
                  Card(
                    child: ListTile(
                      leading: Icon(
                        gave ? Icons.south_west : Icons.north_east,
                        color: colors.transfer,
                      ),
                      title: Text(
                        Money.format(
                          payment.amountMinor,
                          currency: loan.currencyCode,
                        ),
                      ),
                      subtitle: Text(
                        '${AppDates.display(AppDates.fromDb(payment.paidOn))}'
                        ' · ${payment.accountName}'
                        '${payment.note == null || payment.note!.isEmpty ? '' : '\n${payment.note}'}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: context.tr('Delete payment', 'ফেরত মুছুন'),
                        onPressed: () =>
                            _confirmDeletePayment(context, ref, loan, payment),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
            ],
          );
        },
      ),
      floatingActionButton: detail.value?.loan.isSettled ?? true
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _addPayment(context, ref, detail.value!.loan),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add payment', 'ফেরত যোগ করুন')),
            ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: valueColor == null ? null : TextStyle(color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

/// Add one part payment. The amount starts at the full remaining
/// amount; typing a smaller amount records a part payment. More
/// than the remaining amount is refused here and in the repository.
class _AddPaymentSheet extends ConsumerStatefulWidget {
  const _AddPaymentSheet({required this.loan});

  final Loan loan;

  @override
  ConsumerState<_AddPaymentSheet> createState() => _AddPaymentSheetState();
}

class _AddPaymentSheetState extends ConsumerState<_AddPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  final TextEditingController _noteController = TextEditingController();
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _isSaving = false;
  String? _accountError;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: Money.toPlainText(widget.loan.remainingMinor),
    );
    _accountId = widget.loan.accountId;
  }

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
      firstDate: AppDates.fromDb(widget.loan.occurredOn),
      lastDate: DateTime(now.year, now.month, now.day),
      helpText: context.tr('Payment date', 'ফেরতের তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Double-tap guard, same as the loan form.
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
    final amountMinor = Money.parseToMinor(_amountController.text);
    if (amountMinor == null || amountMinor <= 0) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(loanRepositoryProvider)
          .addPayment(
            loanId: widget.loan.id,
            amountMinor: amountMinor,
            accountId: _accountId!,
            paidOn: AppDates.toDb(_date),
            note: _noteController.text,
          );
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidLoanException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the payment'),
              'ফেরত সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final loan = widget.loan;
    final accounts = ref.watch(accountsProvider);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + bottomInset),
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  loan.kind == LoanKind.gave
                      ? context.tr(
                          'Payment received from ${loan.personName}',
                          '${loan.personName} ফেরত দিয়েছে',
                        )
                      : context.tr(
                          'Payment paid to ${loan.personName}',
                          '${loan.personName}-কে ফেরত দিয়েছি',
                        ),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  context.tr(
                    'Remaining: ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}. '
                        'A part payment is fine; more than the remaining '
                        'amount is not allowed.',
                    'বাকি: ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}। '
                        'আংশিক ফেরত চলবে; বাকির বেশি দেওয়া যাবে না।',
                  ),
                ),
                const SizedBox(height: 20),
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
                    prefixText: '${loan.currencyCode} ',
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final error = Money.validateAmountText(value);
                    if (error != null) {
                      return context.tr(error, 'সঠিক পরিমাণ লিখুন');
                    }
                    final minor = Money.parseToMinor(value ?? '');
                    if (minor != null && minor > loan.remainingMinor) {
                      return context.tr(
                        'More than the remaining '
                            '${Money.format(loan.remainingMinor, currency: loan.currencyCode)}',
                        'বাকি ${Money.format(loan.remainingMinor, currency: loan.currencyCode)}-এর বেশি',
                      );
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 20),
                accounts.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text(
                    context.tr(
                      ErrorText.friendly(error, action: 'load your accounts'),
                      'অ্যাকাউন্ট লোড করা যায়নি।',
                    ),
                  ),
                  data: (accountList) {
                    // Only same-currency accounts: mixing currencies
                    // would make the remaining amount wrong.
                    final matching = [
                      for (final item in accountList)
                        if (item.account.currencyCode == loan.currencyCode)
                          item,
                    ];
                    if (_accountId != null &&
                        !matching.any((a) => a.account.id == _accountId)) {
                      // The loan's own account may be archived now;
                      // start from the first matching active account.
                      _accountId = matching.isEmpty
                          ? null
                          : matching.first.account.id;
                    }
                    if (matching.isEmpty) {
                      return Text(
                        context.tr(
                          'No active ${loan.currencyCode} account. '
                              'Unarchive or add one first.',
                          'কোনো সক্রিয় ${loan.currencyCode} অ্যাকাউন্ট নেই। '
                              'আগে একটি যোগ করুন বা আর্কাইভ থেকে ফেরান।',
                        ),
                      );
                    }
                    return DropdownButtonFormField<int>(
                      initialValue: _accountId,
                      decoration: InputDecoration(
                        labelText: loan.kind == LoanKind.gave
                            ? context.tr(
                                'Money came into',
                                'টাকা এসেছে যে অ্যাকাউন্টে',
                              )
                            : context.tr(
                                'Money went from',
                                'টাকা গেছে যে অ্যাকাউন্ট থেকে',
                              ),
                        border: const OutlineInputBorder(),
                        errorText: _accountError,
                      ),
                      items: [
                        for (final item in matching)
                          DropdownMenuItem(
                            value: item.account.id,
                            child: Text(item.account.name),
                          ),
                      ],
                      onChanged: _isSaving
                          ? null
                          : (value) => setState(() {
                              _accountId = value;
                              _accountError = null;
                            }),
                    );
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.calendar_month_outlined),
                  title: Text(context.tr('Payment date', 'ফেরতের তারিখ')),
                  subtitle: Text(AppDates.display(_date)),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: _isSaving ? null : _pickDate,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _noteController,
                  enabled: !_isSaving,
                  decoration: InputDecoration(
                    labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: _isSaving ? null : _save,
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.check),
                  label: Text(context.tr('Save payment', 'ফেরত সেভ করুন')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
