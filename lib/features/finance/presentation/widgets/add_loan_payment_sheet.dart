import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/loan_repository.dart';
import '../../domain/loan.dart';
import '../providers/account_provider.dart';
import '../providers/loan_provider.dart';

/// What happened when the one-form Add Payment sheet closed.
enum AddPaymentResult {
  /// A payment was saved.
  saved,

  /// There was no open loan and the user chose Add loan instead.
  addLoan,

  /// Closed without saving.
  cancelled,
}

/// Opens the add-payment sheet for [loan] and returns true when a
/// payment was saved. Used by the loan detail screen, where the
/// person is already known, so the form has no person dropdown.
Future<bool> showAddLoanPaymentSheet(BuildContext context, Loan loan) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => AddLoanPaymentSheet(loan: loan),
  );
  return saved == true;
}

/// Opens Add Payment as ONE form, straight from the Dena-Paona
/// screen's + menu: the person is chosen from a dropdown at the
/// top of the form and that loan's data (remaining, paid so far,
/// due date) shows below it. No separate picker step.
Future<AddPaymentResult> showAddPaymentFormSheet(
  BuildContext context,
  List<Loan> openLoans,
) async {
  final result = await showModalBottomSheet<AddPaymentResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => AddLoanPaymentSheet(
      openLoans: openLoansForPayment(openLoans, AppDates.today()),
    ),
  );
  return result ?? AddPaymentResult.cancelled;
}

/// Add one part payment.
///
/// Two ways in, same form and same guards (no overpayment,
/// same-currency account, payment date rules, double-tap
/// protection):
/// - [loan] set (detail screen): that loan, no dropdown.
/// - [openLoans] set (+ menu): a person dropdown at the top,
///   preselected to the most urgent open loan; choosing another
///   person refills the amount, account and info section with
///   that loan's data.
class AddLoanPaymentSheet extends ConsumerStatefulWidget {
  const AddLoanPaymentSheet({super.key, this.loan, this.openLoans})
    : assert(loan != null || openLoans != null);

  /// The fixed loan (detail screen), or null in dropdown mode.
  final Loan? loan;

  /// Open loans to choose from (dropdown mode), most urgent first.
  final List<Loan>? openLoans;

  @override
  ConsumerState<AddLoanPaymentSheet> createState() =>
      _AddLoanPaymentSheetState();
}

class _AddLoanPaymentSheetState extends ConsumerState<AddLoanPaymentSheet> {
  final _formKey = GlobalKey<FormState>();
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  Loan? _loan;
  int? _accountId;
  DateTime _date = DateTime.now();
  bool _isSaving = false;
  String? _accountError;

  bool get _dropdownMode => widget.loan == null;

  @override
  void initState() {
    super.initState();
    final initial =
        widget.loan ??
        (widget.openLoans!.isEmpty ? null : widget.openLoans!.first);
    if (initial != null) _applyLoan(initial);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  /// Points the whole form at [loan]: amount back to the full
  /// remaining, account back to the loan's own account, and the
  /// payment date never before the loan day.
  void _applyLoan(Loan loan) {
    _loan = loan;
    _amountController.text = Money.toPlainText(loan.remainingMinor);
    _accountId = loan.accountId;
    _accountError = null;
    final loanDay = AppDates.fromDb(loan.occurredOn);
    if (_date.isBefore(loanDay)) _date = loanDay;
  }

  Future<void> _pickDate() async {
    final loan = _loan!;
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: AppDates.fromDb(loan.occurredOn),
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
    final loan = _loan;
    if (loan == null) return;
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
            loanId: loan.id,
            amountMinor: amountMinor,
            accountId: _accountId!,
            paidOn: AppDates.toDb(_date),
            note: _noteController.text,
          );
      if (!mounted) return;
      Navigator.pop(context, _dropdownMode ? AddPaymentResult.saved : true);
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
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 8, 24, 24 + bottomInset),
        child: _loan == null ? _noOpenLoans(context) : _form(context, _loan!),
      ),
    );
  }

  /// Dropdown mode with nothing open: a friendly message and a
  /// way into Add loan, instead of a form with nobody to pay.
  Widget _noOpenLoans(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(
          Icons.check_circle_outline,
          size: 48,
          color: FinanceColors.of(context).income,
        ),
        const SizedBox(height: 12),
        Text(
          context.tr('No open Dena-Paona', 'খোলা দেনা-পাওনা নেই'),
          style: theme.textTheme.titleLarge,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        Text(
          context.tr(
            'Everything is settled, so there is no payment '
                'to add. Add a loan first when money is '
                'lent or borrowed again.',
            'সব শোধ হয়ে গেছে, তাই ফেরত যোগ করার কিছু নেই। '
                'আবার ধার দিলে বা নিলে আগে দেনা-পাওনা যোগ করুন।',
          ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: () => Navigator.pop(context, AddPaymentResult.addLoan),
          icon: const Icon(Icons.add),
          label: Text(context.tr('Add loan', 'দেনা-পাওনা যোগ করুন')),
        ),
      ],
    );
  }

  Widget _form(BuildContext context, Loan loan) {
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider);
    final today = AppDates.today();
    final overdue = loan.isOverdue(today);
    return Form(
      key: _formKey,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _dropdownMode
                  ? context.tr('Add payment', 'ফেরত যোগ করুন')
                  : loan.kind == LoanKind.gave
                  ? context.tr(
                      'Payment received from ${loan.personName}',
                      '${loan.personName} ফেরত দিয়েছে',
                    )
                  : context.tr(
                      'Payment paid to ${loan.personName}',
                      '${loan.personName}-কে ফেরত দিয়েছি',
                    ),
              style: theme.textTheme.titleLarge,
            ),
            if (_dropdownMode) ...[
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                initialValue: loan.id,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Person', 'মানুষ'),
                  helperText: context.tr(
                    'Whose Dena-Paona is this payment for?',
                    'এই ফেরত কার দেনা-পাওনার?',
                  ),
                  border: const OutlineInputBorder(),
                ),
                items: [
                  for (final item in widget.openLoans!)
                    DropdownMenuItem(
                      value: item.id,
                      child: Text(
                        _personLabel(context, item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _isSaving
                    ? null
                    : (id) {
                        if (id == null || id == _loan?.id) return;
                        setState(
                          () => _applyLoan(
                            widget.openLoans!.firstWhere(
                              (item) => item.id == id,
                            ),
                          ),
                        );
                      },
              ),
            ],
            const SizedBox(height: 16),
            // The selected loan's data, so the amount below is
            // never typed blind.
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    loan.kind == LoanKind.gave
                        ? context.tr(
                            'Paona — ${loan.personName} pays back',
                            'পাওনা — ${loan.personName} ফেরত দেবে',
                          )
                        : context.tr(
                            'Dena — I pay back ${loan.personName}',
                            'দেনা — ${loan.personName}-কে ফেরত দেবো',
                          ),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  _infoLine(
                    context,
                    context.tr('Remaining', 'বাকি'),
                    Money.format(
                      loan.remainingMinor,
                      currency: loan.currencyCode,
                    ),
                    bold: true,
                    color: overdue ? theme.colorScheme.error : null,
                  ),
                  _infoLine(
                    context,
                    context.tr('Total', 'মোট'),
                    Money.format(loan.amountMinor, currency: loan.currencyCode),
                  ),
                  _infoLine(
                    context,
                    context.tr('Paid back so far', 'এখন পর্যন্ত ফেরত'),
                    Money.format(loan.paidMinor, currency: loan.currencyCode),
                  ),
                  if (loan.dueOn != null)
                    _infoLine(
                      context,
                      context.tr('Due date', 'শেষ তারিখ'),
                      AppDates.display(AppDates.fromDb(loan.dueOn!)) +
                          (overdue
                              ? context.tr(
                                  ' · overdue by '
                                      '${loan.overdueDays(today)} '
                                      '${loan.overdueDays(today) == 1 ? 'day' : 'days'}',
                                  ' · ${loan.overdueDays(today)} দিন সময় পার হয়েছে',
                                )
                              : ''),
                      color: overdue ? theme.colorScheme.error : null,
                    ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'A part payment is fine; more than the remaining '
                          'amount is not allowed.',
                      'আংশিক ফেরত চলবে; বাকির বেশি দেওয়া যাবে না।',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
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
                    if (item.account.currencyCode == loan.currencyCode) item,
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
                  // New loan, new account choice: the key makes the
                  // field start again from that loan's account.
                  key: ValueKey('payment-account-${loan.id}'),
                  initialValue: _accountId,
                  isExpanded: true,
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
                        child: Text(
                          item.account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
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
    );
  }

  /// One dropdown row: person, Dena/Paona, remaining — the three
  /// things needed to pick the right loan at a glance.
  String _personLabel(BuildContext context, Loan loan) {
    final remaining = Money.format(
      loan.remainingMinor,
      currency: loan.currencyCode,
    );
    return context.tr(
      '${loan.personName} · ${loan.kind == LoanKind.gave ? 'Paona' : 'Dena'}'
          ' · $remaining remaining',
      '${loan.personName} · ${loan.kind == LoanKind.gave ? 'পাওনা' : 'দেনা'}'
          ' · $remaining বাকি',
    );
  }

  Widget _infoLine(
    BuildContext context,
    String label,
    String value, {
    bool bold = false,
    Color? color,
  }) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: color,
      fontWeight: bold ? FontWeight.w800 : null,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Flexible(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value, style: style, textAlign: TextAlign.end),
          ),
        ],
      ),
    );
  }
}
