import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/cash_reconciliation_repository.dart';
import '../../domain/cash_reconciliation.dart';
import '../providers/cash_reconciliation_provider.dart';
import '../providers/finance_refresh.dart';

/// Cash milano: count the real cash of one account, compare it
/// with the app balance, then either record the count only or
/// adjust the balance to the counted amount with a reason.
///
/// The balance shown is today's derived balance. Future-dated
/// transactions are not in it yet, and the screen says so, so a
/// difference is never "explained" by money that has not moved.
class CashMilanoScreen extends ConsumerStatefulWidget {
  const CashMilanoScreen({super.key});

  @override
  ConsumerState<CashMilanoScreen> createState() => _CashMilanoScreenState();
}

class _CashMilanoScreenState extends ConsumerState<CashMilanoScreen> {
  final _formKey = GlobalKey<FormState>();
  final _countedController = TextEditingController();
  final _reasonController = TextEditingController();

  int? _accountId;
  ReconciliationChoice _choice = ReconciliationChoice.recordOnly;
  bool _isSaving = false;
  bool _isDeleting = false;

  @override
  void dispose() {
    _countedController.dispose();
    _reasonController.dispose();
    super.dispose();
  }

  void _refresh() {
    refreshAllFinanceData(ref);
    ref.invalidate(cashMilanoAccountsProvider);
    ref.invalidate(cashHistoryProvider);
  }

  Future<void> _save(CashMilanoAccount account) async {
    // Double-tap guard: a second tap while saving does nothing, so
    // one count can never be saved (or adjusted) twice. The
    // repository also re-reads the balance inside its transaction.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    final countedMinor = Money.parseToMinor(_countedController.text);
    if (countedMinor == null || countedMinor < 0) return;

    setState(() => _isSaving = true);
    try {
      final plan = await ref
          .read(cashReconciliationRepositoryProvider)
          .add(
            accountId: account.accountId,
            countedMinor: countedMinor,
            choice: _choice,
            reason: _reasonController.text,
          );
      _refresh();
      if (!mounted) return;
      final currency = account.currencyCode;
      final message = plan.differenceMinor == 0
          ? context.tr(
              'Cash milano saved: counted cash matches the app balance.',
              'ক্যাশ মিলানো সেভ হয়েছে: গোনা টাকা অ্যাপের ব্যালেন্সের সঙ্গে মিলেছে।',
            )
          : plan.adjusted
          ? context.tr(
              'Balance adjusted to the counted '
                  '${Money.format(plan.countedMinor, currency: currency)}.',
              'ব্যালেন্স গোনা ${Money.format(plan.countedMinor, currency: currency)}-তে মিলিয়ে দেওয়া হয়েছে।',
            )
          : context.tr(
              'Count recorded. The balance was not changed.',
              'গোনা টাকা লিখে রাখা হয়েছে। ব্যালেন্স বদলানো হয়নি।',
            );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
      setState(() {
        _countedController.clear();
        _reasonController.clear();
        _choice = ReconciliationChoice.recordOnly;
      });
    } catch (error) {
      if (!mounted) return;
      final message = context.tr(
        error is InvalidCashReconciliationException
            ? error.message
            : ErrorText.friendly(error, action: 'save the cash count'),
        'ক্যাশ মিলানো সেভ করা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _confirmDelete(CashReconciliation record) async {
    if (_isDeleting) return;
    final currency = record.currencyCode;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this count?', 'এই গোনার রেকর্ড মুছবেন?'),
        ),
        content: Text(
          record.adjusted
              ? dialogContext.tr(
                  'This deletes the count of '
                      '${_dateLabel(dialogContext, record.reconciledOn)} and '
                      'reverses its adjustment of '
                      '${Money.format(record.differenceMinor.abs(), currency: currency)} '
                      'exactly. The balance returns to what it was '
                      'before the adjustment.',
                  'এতে ${_dateLabel(dialogContext, record.reconciledOn)}-এর গোনার রেকর্ড মুছে যাবে এবং '
                      '${Money.format(record.differenceMinor.abs(), currency: currency)}-এর সমন্বয় ঠিক উল্টে যাবে। '
                      'ব্যালেন্স সমন্বয়ের আগের অবস্থায় ফিরে যাবে।',
                )
              : dialogContext.tr(
                  'This deletes the count record of '
                      '${_dateLabel(dialogContext, record.reconciledOn)}. '
                      'It was record-only, so no balance changes.',
                  'এতে ${_dateLabel(dialogContext, record.reconciledOn)}-এর গোনার রেকর্ড মুছে যাবে। '
                      'এটি শুধু লিখে রাখা ছিল, তাই কোনো ব্যালেন্স বদলাবে না।',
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
    setState(() => _isDeleting = true);
    try {
      await ref.read(cashReconciliationRepositoryProvider).delete(record.id);
      _refresh();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Count record deleted', 'গোনার রেকর্ড মুছে গেছে'),
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      final message = context.tr(
        error is InvalidCashReconciliationException
            ? error.message
            : ErrorText.friendly(error, action: 'delete the count record'),
        'গোনার রেকর্ড মোছা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => _isDeleting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(cashMilanoAccountsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Cash milano', 'ক্যাশ মিলানো'))),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load your accounts'),
            'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(cashMilanoAccountsProvider),
        ),
        data: (accountList) {
          if (accountList.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  context.tr(
                    'Add an account first, then count its cash here.',
                    'আগে একটি অ্যাকাউন্ট যোগ করুন, তারপর এখানে তার টাকা গুনুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          _accountId ??= accountList.first.accountId;
          if (!accountList.any((a) => a.accountId == _accountId)) {
            _accountId = accountList.first.accountId;
          }
          final selected = accountList.firstWhere(
            (a) => a.accountId == _accountId,
          );
          return Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Text(
                  context.tr(
                    'Count the real cash, compare it with the app, '
                        'and record or adjust the difference with a reason.',
                    'আসল টাকা গুনুন, অ্যাপের সঙ্গে মেলান, তারপর পার্থক্য '
                        'শুধু লিখে রাখুন অথবা কারণ দিয়ে মিলিয়ে দিন।',
                  ),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                _sectionTitle(context, 'Accounts', 'অ্যাকাউন্ট'),
                const SizedBox(height: 8),
                for (final account in accountList)
                  _AccountTile(
                    account: account,
                    selected: account.accountId == _accountId,
                    onTap: _isSaving
                        ? null
                        : () => setState(() => _accountId = account.accountId),
                  ),
                const SizedBox(height: 24),
                _sectionTitle(context, 'Count cash', 'টাকা গুনুন'),
                const SizedBox(height: 8),
                _CountForm(
                  account: selected,
                  countedController: _countedController,
                  reasonController: _reasonController,
                  choice: _choice,
                  isSaving: _isSaving,
                  onChoiceChanged: (choice) => setState(() => _choice = choice),
                  onCountedChanged: () => setState(() {}),
                  onSave: () => _save(selected),
                ),
                const SizedBox(height: 24),
                _sectionTitle(
                  context,
                  'History · ${selected.accountName}',
                  'ইতিহাস · ${selected.accountName}',
                ),
                const SizedBox(height: 8),
                _HistoryList(
                  accountId: selected.accountId,
                  isDeleting: _isDeleting,
                  onDelete: _confirmDelete,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String en, String bn) {
    return Text(
      context.tr(en, bn),
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w800),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.selected,
    required this.onTap,
  });

  final CashMilanoAccount account;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = account.lastReconciledOn;
    final lastText = last == null
        ? context.tr('Never counted', 'এখনো গোনা হয়নি')
        : context.tr(
            'Last counted ${_dateLabel(context, last)}'
                '${account.lastDifferenceMinor == 0
                    ? ' · matched'
                    : account.lastAdjusted == true
                    ? ' · adjusted'
                    : ' · recorded only'}',
            'শেষ গোনা ${_dateLabel(context, last)}'
                '${account.lastDifferenceMinor == 0
                    ? ' · মিলেছিল'
                    : account.lastAdjusted == true
                    ? ' · মিলিয়ে দেওয়া'
                    : ' · শুধু লেখা'}',
          );
    return Card(
      clipBehavior: Clip.antiAlias,
      color: selected ? theme.colorScheme.primaryContainer : null,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${account.accountName} (${account.currencyCode})',
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(lastText, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              Text(
                Money.format(
                  account.balanceMinor,
                  currency: account.currencyCode,
                ),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CountForm extends StatelessWidget {
  const _CountForm({
    required this.account,
    required this.countedController,
    required this.reasonController,
    required this.choice,
    required this.isSaving,
    required this.onChoiceChanged,
    required this.onCountedChanged,
    required this.onSave,
  });

  final CashMilanoAccount account;
  final TextEditingController countedController;
  final TextEditingController reasonController;
  final ReconciliationChoice choice;
  final bool isSaving;
  final ValueChanged<ReconciliationChoice> onChoiceChanged;
  final VoidCallback onCountedChanged;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final currency = account.currencyCode;
    final countedMinor = Money.parseToMinor(countedController.text);
    final difference = countedMinor == null
        ? null
        : countedMinor - account.balanceMinor;
    final canAdjust = difference != null && difference != 0;
    final adjusting = choice == ReconciliationChoice.adjust && canAdjust;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _row(
              context,
              context.tr('App balance', 'অ্যাপের ব্যালেন্স'),
              Money.format(account.balanceMinor, currency: currency),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: countedController,
              enabled: !isSaving,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: context.tr('Counted cash', 'গোনা টাকা'),
                prefixText: '$currency ',
                border: const OutlineInputBorder(),
              ),
              onChanged: (_) => onCountedChanged(),
              validator: (value) {
                final error = Money.validateAmountText(value, allowZero: true);
                return error == null
                    ? null
                    : context.tr(error, 'সঠিক পরিমাণ দিন, যেমন 1250.50');
              },
            ),
            const SizedBox(height: 12),
            if (difference != null)
              _row(
                context,
                context.tr('Difference', 'পার্থক্য'),
                difference == 0
                    ? context.tr('Matched', 'মিলে গেছে')
                    : '${difference > 0 ? '+' : '-'}'
                          '${Money.format(difference.abs(), currency: currency)}',
                valueColor: difference == 0 ? colors.income : colors.expense,
              ),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.schedule, size: 16, color: colors.upcoming),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    context.tr(
                      'Future-dated transactions are not in today\'s '
                          'balance yet. Count only the cash you have now.',
                      'ভবিষ্যতের তারিখের লেনদেন এখনো আজকের ব্যালেন্সে ধরা হয়নি। '
                          'শুধু এখন হাতে থাকা টাকাই গুনুন।',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            RadioGroup<ReconciliationChoice>(
              groupValue: choice,
              onChanged: (value) {
                if (!isSaving && value != null) onChoiceChanged(value);
              },
              child: Column(
                children: [
                  RadioListTile<ReconciliationChoice>(
                    contentPadding: EdgeInsets.zero,
                    value: ReconciliationChoice.recordOnly,
                    enabled: !isSaving,
                    title: Text(context.tr('Record only', 'শুধু লিখে রাখুন')),
                    subtitle: Text(
                      context.tr(
                        'Save the count. The balance does not change.',
                        'গোনা টাকা সেভ হবে। ব্যালেন্স বদলাবে না।',
                      ),
                    ),
                  ),
                  RadioListTile<ReconciliationChoice>(
                    contentPadding: EdgeInsets.zero,
                    value: ReconciliationChoice.adjust,
                    enabled: !isSaving && canAdjust,
                    title: Text(
                      context.tr(
                        'Adjust balance to counted cash',
                        'ব্যালেন্স গোনা টাকার সঙ্গে মিলিয়ে দিন',
                      ),
                    ),
                    subtitle: Text(
                      difference == 0
                          ? context.tr(
                              'Already matched, nothing to adjust.',
                              'ইতিমধ্যে মিলে গেছে, মেলানোর কিছু নেই।',
                            )
                          : context.tr(
                              'The balance becomes the counted amount. '
                                  'A reason is required.',
                              'ব্যালেন্স গোনা টাকার সমান হয়ে যাবে। '
                                  'কারণ লেখা বাধ্যতামূলক।',
                            ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: reasonController,
              enabled: !isSaving,
              decoration: InputDecoration(
                labelText: adjusting
                    ? context.tr('Reason (required)', 'কারণ (বাধ্যতামূলক)')
                    : context.tr('Note (optional)', 'নোট (ইচ্ছা হলে)'),
                hintText: context.tr(
                  'For example: forgot to record a purchase',
                  'যেমন: কেনাকাটা লিখতে ভুলে গেছি',
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (adjusting && (value == null || value.trim().isEmpty)) {
                  return context.tr(
                    'Please write the reason for the difference',
                    'পার্থক্যের কারণ লিখুন',
                  );
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: isSaving ? null : onSave,
              icon: isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.balance),
              label: Text(context.tr('Save count', 'গোনা টাকা সেভ করুন')),
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value, {
    Color? valueColor,
  }) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        Text(
          value,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: valueColor,
          ),
        ),
      ],
    );
  }
}

class _HistoryList extends ConsumerWidget {
  const _HistoryList({
    required this.accountId,
    required this.isDeleting,
    required this.onDelete,
  });

  final int accountId;
  final bool isDeleting;
  final ValueChanged<CashReconciliation> onDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(cashHistoryProvider(accountId));
    return history.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (error, _) => _ErrorState(
        message: context.tr(
          ErrorText.friendly(error, action: 'load the count history'),
          'গোনার ইতিহাস লোড করা যায়নি। আবার চেষ্টা করুন।',
        ),
        onRetry: () => ref.invalidate(cashHistoryProvider(accountId)),
      ),
      data: (records) {
        if (records.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              context.tr(
                'No counts yet for this account.',
                'এই অ্যাকাউন্টে এখনো কোনো গোনা হয়নি।',
              ),
            ),
          );
        }
        return Column(
          children: [
            for (final record in records)
              _HistoryTile(
                record: record,
                isDeleting: isDeleting,
                onDelete: () => onDelete(record),
              ),
          ],
        );
      },
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.record,
    required this.isDeleting,
    required this.onDelete,
  });

  final CashReconciliation record;
  final bool isDeleting;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final currency = record.currencyCode;
    final difference = record.differenceMinor;
    final status = difference == 0
        ? context.tr('Matched', 'মিলেছিল')
        : record.adjusted
        ? context.tr('Adjusted', 'মিলিয়ে দেওয়া')
        : context.tr('Recorded only', 'শুধু লেখা');
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              backgroundColor:
                  (difference == 0 ? colors.income : colors.transfer)
                      .withValues(alpha: 0.14),
              foregroundColor: difference == 0
                  ? colors.income
                  : colors.transfer,
              child: const Icon(Icons.balance),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${_dateLabel(context, record.reconciledOn)} · $status',
                    style: theme.textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'Counted ${Money.format(record.countedMinor, currency: currency)}'
                          ' · App ${Money.format(record.appBalanceMinor, currency: currency)}',
                      'গোনা ${Money.format(record.countedMinor, currency: currency)}'
                          ' · অ্যাপ ${Money.format(record.appBalanceMinor, currency: currency)}',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                  Text(
                    context.tr(
                      'Difference '
                          '${difference > 0
                              ? '+'
                              : difference < 0
                              ? '-'
                              : ''}'
                          '${Money.format(difference.abs(), currency: currency)}',
                      'পার্থক্য '
                          '${difference > 0
                              ? '+'
                              : difference < 0
                              ? '-'
                              : ''}'
                          '${Money.format(difference.abs(), currency: currency)}',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: difference == 0 ? colors.income : colors.expense,
                    ),
                  ),
                  if (record.reason != null && record.reason!.isNotEmpty)
                    Text(
                      record.reason!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: context.tr('Delete count', 'গোনার রেকর্ড মুছুন'),
              onPressed: isDeleting ? null : onDelete,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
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
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: onRetry,
            child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
          ),
        ],
      ),
    ),
  );
}

/// 'YYYY-MM-DD' with a Bangla month name in Bangla mode.
String _dateLabel(BuildContext context, String dbDate) {
  final date = AppDates.fromDb(dbDate);
  return context.tr(
    AppDates.display(date),
    '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
  );
}
