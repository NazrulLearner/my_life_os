import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../domain/loan.dart';

/// One Dena-Paona loan as a card. Shared by the main screen
/// (open loans) and the Settled screen (finished loans).
class LoanTile extends StatelessWidget {
  const LoanTile({
    super.key,
    required this.loan,
    required this.today,
    required this.onTap,
  });

  final Loan loan;
  final String today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final gave = loan.kind == LoanKind.gave;
    final overdue = loan.isOverdue(today);
    final color = gave ? colors.income : colors.expense;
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
                backgroundColor: color.withValues(alpha: 0.14),
                foregroundColor: color,
                child: Icon(gave ? Icons.north_east : Icons.south_west),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loan.personName,
                      style: theme.textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      context.tr(
                        '${gave ? 'I gave' : 'I took'} '
                            '${Money.format(loan.amountMinor, currency: loan.currencyCode)}'
                            ' · ${AppDates.display(AppDates.fromDb(loan.occurredOn))}'
                            ' · ${loan.accountName}',
                        '${gave ? 'দিয়েছি' : 'নিয়েছি'} '
                            '${Money.format(loan.amountMinor, currency: loan.currencyCode)}'
                            ' · ${AppDates.display(AppDates.fromDb(loan.occurredOn))}'
                            ' · ${loan.accountName}',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                    if (loan.isSettled && loan.lastPaymentOn != null)
                      Text(
                        context.tr(
                          'Settled ${AppDates.display(AppDates.fromDb(loan.lastPaymentOn!))}',
                          'শোধ হয়েছে ${AppDates.display(AppDates.fromDb(loan.lastPaymentOn!))}',
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    if (loan.paidMinor > 0 && !loan.isSettled)
                      Text(
                        context.tr(
                          'Paid back ${Money.format(loan.paidMinor, currency: loan.currencyCode)} so far',
                          'এখন পর্যন্ত ফেরত ${Money.format(loan.paidMinor, currency: loan.currencyCode)}',
                        ),
                        style: theme.textTheme.bodySmall,
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (loan.isSettled)
                          _LoanChip(
                            label: context.tr('Settled', 'শোধ হয়েছে'),
                            color: colors.income,
                            icon: Icons.check,
                          )
                        else if (overdue)
                          _LoanChip(
                            label: context.tr(
                              'Overdue by ${loan.overdueDays(today)} '
                                  '${loan.overdueDays(today) == 1 ? 'day' : 'days'}',
                              '${loan.overdueDays(today)} দিন সময় পার হয়েছে',
                            ),
                            color: theme.colorScheme.error,
                            icon: Icons.warning_amber_outlined,
                          )
                        else if (loan.dueOn != null)
                          _LoanChip(
                            label: context.tr(
                              'Due ${AppDates.display(AppDates.fromDb(loan.dueOn!))}',
                              'শেষ তারিখ ${AppDates.display(AppDates.fromDb(loan.dueOn!))}',
                            ),
                            color: colors.upcoming,
                            icon: Icons.schedule,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    Money.format(
                      loan.isSettled ? loan.amountMinor : loan.remainingMinor,
                      currency: loan.currencyCode,
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: overdue ? theme.colorScheme.error : color,
                    ),
                  ),
                  Text(
                    loan.isSettled
                        ? context.tr('settled', 'শোধ')
                        : context.tr('remaining', 'বাকি'),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoanChip extends StatelessWidget {
  const _LoanChip({
    required this.label,
    required this.color,
    required this.icon,
  });

  final String label;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
