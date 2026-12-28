import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/money.dart';
import '../../domain/account.dart';

/// One account in the list: name, type and current balance.
class AccountCard extends StatelessWidget {
  const AccountCard({super.key, required this.item, required this.onTap});

  final AccountWithBalance item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final account = item.account;
    final isNegative = item.balanceMinor < 0;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              CircleAvatar(child: Icon(account.type.icon)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      account.name,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      context.tr(
                        account.type.label,
                        switch (account.type.code) {
                          'cash' => 'নগদ',
                          'bank' => 'ব্যাংক',
                          'wallet' => 'ওয়ালেট',
                          _ => account.type.label,
                        },
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (item.setAsideMinor > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          item.isOverAllocated
                              ? context.tr(
                                  'Set aside ${Money.format(item.setAsideMinor)} '
                                      '· Over by ${Money.format(-item.availableMinor)}',
                                  'আলাদা রাখা ${Money.format(item.setAsideMinor)} '
                                      '· বেশি হয়েছে ${Money.format(-item.availableMinor)}',
                                )
                              : context.tr(
                                  'Set aside ${Money.format(item.setAsideMinor)} '
                                      '· Available ${Money.format(item.availableMinor)}',
                                  'আলাদা রাখা ${Money.format(item.setAsideMinor)} '
                                      '· খরচ করা যাবে ${Money.format(item.availableMinor)}',
                                ),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: item.isOverAllocated
                                ? FinanceColors.of(context).expense
                                : theme.colorScheme.primary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                Money.format(item.balanceMinor, currency: account.currencyCode),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: isNegative ? FinanceColors.of(context).expense : null,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
