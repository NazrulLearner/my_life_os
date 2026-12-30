import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/bill_repository.dart';
import '../../domain/bill.dart';
import '../providers/bill_provider.dart';
import '../providers/finance_refresh.dart';
import '../widgets/bill_widgets.dart';
import '../widgets/mark_bill_paid_sheet.dart';

/// One bill: its next unpaid due date with Mark paid, the full
/// payment history (deleting a payment reverses its expense
/// exactly), and edit / deactivate / delete.
///
/// Delete is offered only when the bill has no payments; with
/// history, deactivating is the way — future dues stop and the
/// paid history stays.
class BillDetailScreen extends ConsumerWidget {
  const BillDetailScreen({super.key, required this.billId});

  final int billId;

  void _refresh(WidgetRef ref) {
    refreshAllFinanceData(ref);
    refreshBillsData(ref);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, Bill bill) async {
    await context.push(AppRoutes.billForm, extra: bill);
    if (context.mounted) refreshBillsData(ref);
  }

  Future<void> _markPaid(
    BuildContext context,
    WidgetRef ref,
    BillOccurrence occurrence,
  ) async {
    final saved = await showMarkBillPaidSheet(context, occurrence);
    if (saved && context.mounted) {
      _refresh(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              '${occurrence.bill.name} marked paid',
              '${occurrence.bill.name} পরিশোধ হয়েছে',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _setActive(
    BuildContext context,
    WidgetRef ref,
    Bill bill,
    bool isActive,
  ) async {
    try {
      await ref.read(billRepositoryProvider).setBillActive(bill.id, isActive);
      if (!context.mounted) return;
      refreshBillsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isActive
                ? context.tr(
                    '${bill.name} is active again',
                    '${bill.name} আবার চালু হয়েছে',
                  )
                : context.tr(
                    '${bill.name} deactivated. Future dues stop; '
                        'history stays.',
                    '${bill.name} বন্ধ করা হয়েছে। ভবিষ্যতের বিল '
                        'বন্ধ; ইতিহাস থাকবে।',
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidBillException
                  ? error.message
                  : ErrorText.friendly(error, action: 'update the bill'),
              'বিল বদলানো যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _confirmDeleteBill(
    BuildContext context,
    WidgetRef ref,
    Bill bill,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('Delete this bill?', 'এই বিল মুছবেন?')),
        content: Text(
          dialogContext.tr(
            'This permanently deletes ${bill.name}. It has no '
                'payments, so no expense or balance changes. '
                'This cannot be undone.',
            '${bill.name} স্থায়ীভাবে মুছে যাবে। এর কোনো পরিশোধ '
                'নেই, তাই কোনো খরচ বা ব্যালেন্স বদলাবে না। '
                'এটা আর ফেরানো যাবে না।',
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
      await ref.read(billRepositoryProvider).deleteBill(bill.id);
      if (!context.mounted) return;
      refreshBillsData(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('${bill.name} deleted', '${bill.name} মুছে গেছে'),
          ),
        ),
      );
      context.pop();
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidBillException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the bill'),
              'বিল মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _confirmDeletePayment(
    BuildContext context,
    WidgetRef ref,
    Bill bill,
    BillPayment payment,
  ) async {
    final amount = Money.format(
      payment.amountMinor,
      currency: bill.currencyCode,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Delete this payment?', 'এই পরিশোধ মুছবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            'This deletes the $amount payment for the period due '
                '${billDateText(dialogContext, payment.dueOn)} and '
                'its expense, so the ${payment.accountName} '
                'balance goes back up by $amount and the period '
                'opens again. This cannot be undone.',
            '${billDateText(dialogContext, payment.dueOn)} শেষ '
                'তারিখের $amount পরিশোধ ও তার খরচ মুছে যাবে, '
                '${payment.accountName} অ্যাকাউন্টের ব্যালেন্স '
                '$amount বেড়ে যাবে এবং ওই সময়ের বিল আবার বাকি '
                'দেখাবে। এটা আর ফেরানো যাবে না।',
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
      await ref.read(billRepositoryProvider).deletePayment(payment.id);
      if (!context.mounted) return;
      _refresh(ref);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Payment deleted', 'পরিশোধ মুছে গেছে')),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidBillException
                  ? error.message
                  : ErrorText.friendly(error, action: 'delete the payment'),
              'পরিশোধ মোছা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(billDetailProvider(billId));
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Bill', 'বিল'))),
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
                    ErrorText.friendly(error, action: 'load the bill'),
                    'বিল লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(billDetailProvider(billId)),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (data) {
          if (data == null) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  context.tr('This bill no longer exists.', 'এই বিল আর নেই।'),
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return _body(context, ref, data);
        },
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, BillDetail data) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final bill = data.bill;
    final today = AppDates.today();
    final nextUnpaid = earliestUnpaidOccurrence(bill, data.payments, today);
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
                    Expanded(
                      child: Text(
                        bill.name,
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!bill.isActive)
                      Chip(
                        label: Text(context.tr('Inactive', 'বন্ধ আছে')),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  billAmountText(context, bill),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: colors.expense,
                  ),
                ),
                const SizedBox(height: 12),
                _infoLine(
                  context,
                  context.tr('How often', 'কত দিন পরপর'),
                  billFrequencyLabel(context, bill.frequency),
                ),
                _infoLine(
                  context,
                  context.tr('First due date', 'প্রথম শেষ তারিখ'),
                  billDateText(context, bill.anchorDate),
                ),
                _infoLine(
                  context,
                  context.tr('Paid from', 'পরিশোধ হয়'),
                  '${bill.accountName} (${bill.currencyCode})',
                ),
                _infoLine(
                  context,
                  context.tr('Expense category', 'খরচের ক্যাটাগরি'),
                  bill.categoryName,
                ),
                _infoLine(
                  context,
                  context.tr('Reminder', 'মনে করানো'),
                  bill.remindDaysBefore == 0
                      ? context.tr('On the due day', 'শেষ দিনে')
                      : context.tr(
                          '${bill.remindDaysBefore} day(s) before',
                          '${bill.remindDaysBefore} দিন আগে',
                        ),
                ),
                if (bill.note != null && bill.note!.isNotEmpty)
                  _infoLine(context, context.tr('Note', 'নোট'), bill.note!),
                if (nextUnpaid != null) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr(
                                'Next due: '
                                    '${billDateText(context, nextUnpaid.dueOn)}',
                                'পরের শেষ তারিখ: '
                                    '${billDateText(context, nextUnpaid.dueOn)}',
                              ),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            BillStateChip(occurrence: nextUnpaid, today: today),
                          ],
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: () => _markPaid(context, ref, nextUnpaid),
                        icon: const Icon(Icons.check),
                        label: Text(context.tr('Mark paid', 'পরিশোধ')),
                      ),
                    ],
                  ),
                ] else if (!bill.isActive) ...[
                  const SizedBox(height: 12),
                  Text(
                    context.tr(
                      'This bill is inactive: no future dues or '
                          'reminders. Its payment history below '
                          'stays.',
                      'এই বিল বন্ধ আছে: ভবিষ্যতে বিল বা মনে করানো '
                          'নেই। নিচের পরিশোধের ইতিহাস থাকবে।',
                    ),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _edit(context, ref, bill),
                icon: const Icon(Icons.edit_outlined),
                label: Text(context.tr('Edit', 'বদলান')),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _setActive(context, ref, bill, !bill.isActive),
                icon: Icon(
                  bill.isActive
                      ? Icons.pause_circle_outline
                      : Icons.play_circle_outline,
                ),
                label: Text(
                  bill.isActive
                      ? context.tr('Deactivate', 'বন্ধ করুন')
                      : context.tr('Reactivate', 'আবার চালু করুন'),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!bill.hasPayments)
          OutlinedButton.icon(
            onPressed: () => _confirmDeleteBill(context, ref, bill),
            icon: Icon(Icons.delete_outline, color: theme.colorScheme.error),
            label: Text(
              context.tr('Delete bill', 'বিল মুছুন'),
              style: TextStyle(color: theme.colorScheme.error),
            ),
          )
        else
          Text(
            context.tr(
              'This bill has payment history, so it cannot be '
                  'deleted. Deactivate it instead when it ends: '
                  'future dues stop and the history stays.',
              'এই বিলের পরিশোধের ইতিহাস আছে, তাই মোছা যাবে না। '
                  'শেষ হলে বন্ধ করে দিন: ভবিষ্যতের বিল বন্ধ হবে, '
                  'ইতিহাস থাকবে।',
            ),
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 24),
        Text(
          context.tr(
            'Payment history (${data.payments.length})',
            'পরিশোধের ইতিহাস (${data.payments.length})',
          ),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        if (data.payments.isEmpty)
          Text(
            context.tr(
              'Nothing paid yet. Mark paid records the expense '
                  'and fills this history.',
              'এখনো কিছু পরিশোধ হয়নি। পরিশোধ করলে খরচ লেখা '
                  'হবে এবং এখানে ইতিহাস আসবে।',
            ),
          )
        else
          for (final payment in data.payments) ...[
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      backgroundColor: colors.income.withValues(alpha: 0.14),
                      foregroundColor: colors.income,
                      child: const Icon(Icons.check),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            Money.format(
                              payment.amountMinor,
                              currency: bill.currencyCode,
                            ),
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            context.tr(
                              'Due ${billDateText(context, payment.dueOn)}'
                                  ' · paid ${billDateText(context, payment.paidOn)}',
                              'শেষ তারিখ ${billDateText(context, payment.dueOn)}'
                                  ' · পরিশোধ ${billDateText(context, payment.paidOn)}',
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                          Text(
                            payment.accountName,
                            style: theme.textTheme.bodySmall,
                          ),
                          if (payment.note != null && payment.note!.isNotEmpty)
                            Text(
                              payment.note!,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: context.tr(
                        'Delete payment (reverses the expense)',
                        'পরিশোধ মুছুন (খরচ ফিরে যাবে)',
                      ),
                      onPressed: () =>
                          _confirmDeletePayment(context, ref, bill, payment),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
      ],
    );
  }

  Widget _infoLine(BuildContext context, String label, String value) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(child: Text(value, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
