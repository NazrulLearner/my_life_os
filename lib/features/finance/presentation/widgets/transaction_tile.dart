import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/transaction_type.dart';

/// One transaction in the list.
/// A future-dated transaction is marked "Upcoming" with its date.
class TransactionTile extends StatelessWidget {
  const TransactionTile({super.key, required this.transaction, this.onTap});

  final FinanceTransaction transaction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final item = transaction;

    final isIncome = item.type == TransactionType.income;
    final isExpense = item.type == TransactionType.expense;
    final isTransfer = item.type == TransactionType.transfer;

    final amountColor = isIncome
        ? colors.income
        : isExpense
        ? colors.expense
        : colors.transfer;
    final sign = item.type.isInflow
        ? '+'
        : item.type.isOutflow
        ? '-'
        : '';

    final title = isTransfer
        ? context.tr('Transfer', 'ট্রান্সফার')
        : item.type.isLoan
        ? context.tr('Dena-Paona', 'দেনা-পাওনা')
        : item.type.isAdjustment
        ? context.tr('Cash milano', 'ক্যাশ মিলানো')
        : (item.categoryName ?? context.tr('No category', 'ক্যাটাগরি নেই'));
    final subtitle = isTransfer
        ? '${item.accountName} → ${item.toAccountName ?? ''}'
        : item.accountName;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: amountColor.withValues(alpha: 0.14),
                foregroundColor: amountColor,
                child: Icon(item.type.icon),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (item.note != null)
                      Text(
                        item.note!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontStyle: FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 4),
                    if (item.isFuture) ...[
                      Row(
                        children: [
                          Icon(
                            Icons.schedule,
                            size: 14,
                            color: colors.upcoming,
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              context.tr(
                                'Upcoming · ${AppDates.display(item.occurredOn)}',
                                'আসছে · ${_dateLabel(context, item.occurredOn)}',
                              ),
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: colors.upcoming,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        context.tr(
                          'Not counted in balances until this date',
                          'এই তারিখের আগে ব্যালেন্সে ধরা হবে না',
                        ),
                        style: theme.textTheme.labelSmall,
                      ),
                    ] else
                      Text(
                        _dateLabel(context, item.occurredOn),
                        style: theme.textTheme.labelMedium,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '$sign${Money.format(item.amountMinor)}',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: amountColor,
                ),
              ),
            ],
          ),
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
