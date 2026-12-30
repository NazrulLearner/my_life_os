import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../domain/bill.dart';

/// Translated frequency name.
String billFrequencyLabel(BuildContext context, BillFrequency frequency) {
  return switch (frequency) {
    BillFrequency.monthly => context.tr('Monthly', 'মাসিক'),
    BillFrequency.weekly => context.tr('Weekly', 'সাপ্তাহিক'),
    BillFrequency.yearly => context.tr('Yearly', 'বাৎসরিক'),
  };
}

/// '12 Jan 2027' for a 'YYYY-MM-DD', Bangla month in Bangla mode.
String billDateText(BuildContext context, String dbDate) {
  final date = AppDates.fromDb(dbDate);
  return context.tr(
    AppDates.display(date),
    '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
  );
}

/// Month + year label, e.g. 'January 2027' / 'জানুয়ারি 2027'.
String billMonthLabel(BuildContext context, int year, int month) {
  const en = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const bn = [
    'জানুয়ারি',
    'ফেব্রুয়ারি',
    'মার্চ',
    'এপ্রিল',
    'মে',
    'জুন',
    'জুলাই',
    'আগস্ট',
    'সেপ্টেম্বর',
    'অক্টোবর',
    'নভেম্বর',
    'ডিসেম্বর',
  ];
  return context.tr('${en[month - 1]} $year', '${bn[month - 1]} $year');
}

/// The expected amount text of a bill: the fixed amount, the
/// estimate marked as such, or "amount varies".
String billAmountText(BuildContext context, Bill bill) {
  final amount = bill.amountMinor;
  if (amount == null) {
    return context.tr('Amount varies', 'পরিমাণ বদলায়');
  }
  final formatted = Money.format(amount, currency: bill.currencyCode);
  return bill.isVariable
      ? context.tr('About $formatted', 'প্রায় $formatted')
      : formatted;
}

/// Per-currency totals as one line, e.g. 'QAR 1,250.00 · BDT
/// 5,000.00'. Currencies are listed side by side, never added.
String billTotalsText(Map<String, int> byCurrency) {
  final currencies = byCurrency.keys.toList()..sort();
  return [
    for (final currency in currencies)
      Money.format(byCurrency[currency]!, currency: currency),
  ].join(' · ');
}

/// Chip colour per state: red overdue, amber due today, green
/// paid, blue upcoming.
Color billStateColor(BuildContext context, BillOccurrenceState state) {
  final colors = FinanceColors.of(context);
  return switch (state) {
    BillOccurrenceState.paid => colors.income,
    BillOccurrenceState.overdue => colors.expense,
    BillOccurrenceState.dueToday => colors.upcoming,
    BillOccurrenceState.upcoming => colors.transfer,
  };
}

/// Short state text, e.g. 'Paid 5 Jan 2027', 'Overdue by 3
/// days', 'Due today', 'Due in 4 days'.
String billStateText(
  BuildContext context,
  BillOccurrence occurrence,
  String today,
) {
  switch (occurrence.stateOn(today)) {
    case BillOccurrenceState.paid:
      final paidOn = billDateText(context, occurrence.payment!.paidOn);
      return context.tr('Paid $paidOn', 'পরিশোধ $paidOn');
    case BillOccurrenceState.overdue:
      final days = AppDates.daysBetween(occurrence.dueOn, today);
      return days == 1
          ? context.tr('Overdue by 1 day', '১ দিন সময় পার হয়েছে')
          : context.tr('Overdue by $days days', '$days দিন সময় পার হয়েছে');
    case BillOccurrenceState.dueToday:
      return context.tr('Due today', 'আজই শেষ দিন');
    case BillOccurrenceState.upcoming:
      final days = AppDates.daysBetween(today, occurrence.dueOn);
      return days == 1
          ? context.tr('Due tomorrow', 'আগামীকাল শেষ দিন')
          : context.tr('Due in $days days', '$days দিনে শেষ দিন');
  }
}

/// The coloured state pill shown on the calendar and detail.
class BillStateChip extends StatelessWidget {
  const BillStateChip({
    super.key,
    required this.occurrence,
    required this.today,
  });

  final BillOccurrence occurrence;
  final String today;

  @override
  Widget build(BuildContext context) {
    final color = billStateColor(context, occurrence.stateOn(today));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        billStateText(context, occurrence, today),
        style: Theme.of(context).textTheme.labelMedium
            ?.copyWith(color: color, fontWeight: FontWeight.w800),
      ),
    );
  }
}

/// The short note that keeps bills and recurring items apart,
/// shown on the calendar and its empty state: the same rent in
/// both places would be counted twice.
class BillVsRecurringHint extends StatelessWidget {
  const BillVsRecurringHint({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.surfaceContainerLow,
      elevation: 0,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.info_outline,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                context.tr(
                  'Bills track due dates: the amount may vary, '
                      'overdue bills stay visible, and Mark paid '
                      'records the expense. Recurring asks first '
                      'about a suggested monthly income/expense. '
                      'Keep each rent or bill in only ONE of the '
                      'two places, or it will be counted twice.',
                  'বিলে শেষ তারিখের হিসাব থাকে: পরিমাণ বদলাতে '
                      'পারে, সময় পার হওয়া বিল দেখা যায়, আর '
                      '“পরিশোধ করুন” চাপলে খরচ লেখা হয়। '
                      'রিকারিং প্রতি মাসে আগে জিজ্ঞেস করে। '
                      'প্রতিটি ভাড়া বা বিল শুধু এক জায়গায় '
                      'রাখুন, না হলে দুইবার হিসাব হবে।',
                ),
                style: theme.textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
