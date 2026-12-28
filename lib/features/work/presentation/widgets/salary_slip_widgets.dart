import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../domain/salary_slip.dart';

/// Shared salary-slip text and small widgets, so the list, detail
/// and form always say the same thing in both languages.

String salaryPeriodText(BuildContext context, String period) =>
    SalaryPeriod.label(period, bangla: context.isBangla);

String salaryDateText(BuildContext context, String dbDate) =>
    AppDates.display(AppDates.fromDb(dbDate));

/// Signed difference: '+QAR 50.00' / '−QAR 50.00' / 'QAR 0.00'.
String salarySignedMoney(int minor) {
  if (minor > 0) return '+${Money.format(minor)}';
  if (minor < 0) return '−${Money.format(-minor)}';
  return Money.format(0);
}

Color salaryDifferenceColor(BuildContext context, int minor) {
  final scheme = Theme.of(context).colorScheme;
  if (minor > 0) return Colors.green.shade700;
  if (minor < 0) return scheme.error;
  return scheme.onSurfaceVariant;
}

String salaryStateText(BuildContext context, SalarySlip slip, String today) {
  return switch (slip.stateOn(today)) {
    SalarySlipState.received => context.tr('Received', 'পাওয়া গেছে'),
    SalarySlipState.overdue => context.tr(
      'Not received yet',
      'এখনো পাওয়া যায়নি',
    ),
    SalarySlipState.waiting => context.tr('Expected', 'প্রত্যাশিত'),
  };
}

/// Received (green) / overdue (red) / waiting (neutral) chip.
class SalaryStateChip extends StatelessWidget {
  const SalaryStateChip({super.key, required this.slip, required this.today});

  final SalarySlip slip;
  final String today;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = slip.stateOn(today);
    final (icon, background, foreground) = switch (state) {
      SalarySlipState.received => (
        Icons.check_circle_outline,
        Colors.green.shade50,
        Colors.green.shade800,
      ),
      SalarySlipState.overdue => (
        Icons.schedule,
        scheme.errorContainer,
        scheme.onErrorContainer,
      ),
      SalarySlipState.waiting => (
        Icons.hourglass_empty,
        scheme.surfaceContainerHighest,
        scheme.onSurfaceVariant,
      ),
    };
    return Chip(
      avatar: Icon(icon, size: 16, color: foreground),
      label: Text(salaryStateText(context, slip, today)),
      backgroundColor: background,
      labelStyle: TextStyle(color: foreground, fontSize: 12),
      visualDensity: VisualDensity.compact,
      side: BorderSide.none,
    );
  }
}

/// One label/value line in a slip summary.
class SalarySummaryRow extends StatelessWidget {
  const SalarySummaryRow({
    super.key,
    required this.label,
    required this.value,
    this.bold = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final style = bold
        ? const TextStyle(fontWeight: FontWeight.w700)
        : const TextStyle();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: 12),
          Text(
            value,
            style: style.copyWith(color: valueColor),
            textAlign: TextAlign.end,
          ),
        ],
      ),
    );
  }
}
