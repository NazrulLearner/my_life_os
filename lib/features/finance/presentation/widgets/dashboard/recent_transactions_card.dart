import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
import '../../../../../core/i18n/language_scope.dart';
import '../../../../../core/utils/app_dates.dart';
import '../../../../../core/utils/money.dart';
import '../../../domain/finance_transaction.dart';
import '../../../domain/transaction_type.dart';
import 'dashboard_section.dart';

/// The latest transactions that have already happened.
class RecentTransactionsCard extends StatelessWidget {
  const RecentTransactionsCard({
    super.key,
    required this.recent,
    required this.upcomingCount,
    required this.onOpenAll,
    required this.onOpenTransaction,
    required this.onAdd,
  });

  final List<FinanceTransaction> recent;
  final int upcomingCount;
  final VoidCallback onOpenAll;
  final ValueChanged<FinanceTransaction> onOpenTransaction;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return DashboardCard(
      title: context.tr('Recent transactions', 'সাম্প্রতিক লেনদেন'),
      icon: Icons.receipt_long_outlined,
      actionLabel: context.tr('View all', 'সব দেখুন'),
      onAction: onOpenAll,
      child: recent.isEmpty
          ? DashboardEmpty(
              message: context.tr('No transactions yet.', 'এখনো লেনদেন নেই।'),
              buttonLabel: context.tr('Add a transaction', 'লেনদেন যোগ করুন'),
              onPressed: onAdd,
            )
          : Column(
              children: [
                for (var i = 0; i < recent.length; i++) ...[
                  _Row(
                    item: recent[i],
                    onTap: () => onOpenTransaction(recent[i]),
                  ),
                  if (i != recent.length - 1)
                    Divider(
                      height: 1,
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.5,
                      ),
                    ),
                ],
                if (upcomingCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        context.tr(
                          '$upcomingCount upcoming ${upcomingCount == 1 ? 'transaction' : 'transactions'} '
                              'not counted yet',
                          '$upcomingCountটি আসন্ন লেনদেন এখনো ধরা হয়নি',
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: FinanceColors.of(context).upcoming,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.onTap});

  final FinanceTransaction item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final isTransfer = item.type == TransactionType.transfer;
    final color = switch (item.type) {
      TransactionType.income => colors.income,
      TransactionType.expense => colors.expense,
      TransactionType.transfer => colors.transfer,
      TransactionType.loanOut => colors.transfer,
      TransactionType.loanIn => colors.transfer,
      TransactionType.adjustmentIn => colors.transfer,
      TransactionType.adjustmentOut => colors.transfer,
    };
    final sign = switch (item.type) {
      TransactionType.income => '+',
      TransactionType.expense => '-',
      TransactionType.transfer => '',
      TransactionType.loanOut => '-',
      TransactionType.loanIn => '+',
      TransactionType.adjustmentIn => '+',
      TransactionType.adjustmentOut => '-',
    };
    final title = isTransfer
        ? context.tr('Transfer', 'ট্রান্সফার')
        : item.type.isLoan
        ? context.tr('Dena-Paona', 'দেনা-পাওনা')
        : item.type.isAdjustment
        ? context.tr('Cash milano', 'ক্যাশ মিলানো')
        : (item.categoryName ?? context.tr('No category', 'ক্যাটাগরি নেই'));
    final where = isTransfer
        ? '${item.accountName} → ${item.toAccountName ?? ''}'
        : item.accountName;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: color.withValues(alpha: 0.14),
              foregroundColor: color,
              child: Icon(item.type.icon, size: 18),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyLarge,
                  ),
                  Text(
                    '${_dateLabel(context, item.occurredOn)} · $where',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              '$sign${Money.format(item.amountMinor)}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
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
