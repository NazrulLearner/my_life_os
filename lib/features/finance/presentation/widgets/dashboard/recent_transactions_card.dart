import 'package:flutter/material.dart';

import '../../../../../core/theme/finance_colors.dart';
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
      title: 'Recent transactions',
      icon: Icons.receipt_long_outlined,
      actionLabel: 'View all',
      onAction: onOpenAll,
      child: recent.isEmpty
          ? DashboardEmpty(
              message: 'No transactions yet.',
              buttonLabel: 'Add a transaction',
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
                      color: theme.colorScheme.outlineVariant
                          .withValues(alpha: 0.5),
                    ),
                ],
                if (upcomingCount > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '$upcomingCount upcoming ${upcomingCount == 1 ? 'transaction' : 'transactions'} '
                        'not counted yet',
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
    };
    final sign = switch (item.type) {
      TransactionType.income => '+',
      TransactionType.expense => '-',
      TransactionType.transfer => '',
    };
    final title = isTransfer ? 'Transfer' : (item.categoryName ?? 'No category');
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
                    '${AppDates.display(item.occurredOn)} · $where',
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
              style: theme.textTheme.titleSmall
                  ?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
      ),
    );
  }
}
