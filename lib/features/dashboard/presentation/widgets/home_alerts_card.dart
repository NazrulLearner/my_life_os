import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../domain/home_alerts.dart';

/// Which alert line was tapped, so Home can open that screen.
enum HomeAlertKind { documents, bills, salarySlips }

/// "Needs attention" card on Home: one tappable line per area
/// that has something overdue/expiring/due soon. Shown only
/// when there is something to say (or a check failed, so Home
/// never claims all-clear on missing data).
class HomeAlertsCard extends StatelessWidget {
  const HomeAlertsCard({
    super.key,
    required this.alerts,
    required this.onOpen,
    this.hasError = false,
  });

  final HomeAlerts alerts;
  final ValueChanged<HomeAlertKind> onOpen;

  /// A provider failed: say so instead of hiding the card.
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = FinanceColors.of(context);
    final lines = <Widget>[
      if (alerts.documentsAttention > 0)
        _line(
          context,
          icon: Icons.badge_outlined,
          color: alerts.documentsExpired > 0 ? colors.expense : colors.upcoming,
          text: context.tr(
            [
              if (alerts.documentsExpired > 0)
                '${alerts.documentsExpired} document${alerts.documentsExpired == 1 ? '' : 's'} expired',
              if (alerts.documentsExpiringSoon > 0)
                '${alerts.documentsExpiringSoon} expiring within 30 days',
            ].join(' · '),
            [
              if (alerts.documentsExpired > 0)
                '${alerts.documentsExpired}টি কাগজের মেয়াদ শেষ',
              if (alerts.documentsExpiringSoon > 0)
                '${alerts.documentsExpiringSoon}টির মেয়াদ 30 দিনের মধ্যে শেষ',
            ].join(' · '),
          ),
          onTap: () => onOpen(HomeAlertKind.documents),
        ),
      if (alerts.billsAttention > 0)
        _line(
          context,
          icon: Icons.payments_outlined,
          color: alerts.billsOverdue > 0 ? colors.expense : colors.upcoming,
          text: context.tr(
            [
              if (alerts.billsOverdue > 0)
                '${alerts.billsOverdue} bill${alerts.billsOverdue == 1 ? '' : 's'} overdue',
              if (alerts.billsDueSoon > 0)
                '${alerts.billsDueSoon} due within 7 days',
            ].join(' · '),
            [
              if (alerts.billsOverdue > 0)
                '${alerts.billsOverdue}টি বিলের সময় পার হয়েছে',
              if (alerts.billsDueSoon > 0)
                '${alerts.billsDueSoon}টি বিল 7 দিনের মধ্যে দিতে হবে',
            ].join(' · '),
          ),
          onTap: () => onOpen(HomeAlertKind.bills),
        ),
      if (alerts.salarySlipsOverdue > 0)
        _line(
          context,
          icon: Icons.receipt_long_outlined,
          color: colors.expense,
          text: context.tr(
            '${alerts.salarySlipsOverdue} salary slip${alerts.salarySlipsOverdue == 1 ? '' : 's'} overdue — not marked received',
            '${alerts.salarySlipsOverdue}টি বেতনের স্লিপের সময় পার হয়েছে — পেয়েছেন বলে চিহ্নিত নয়',
          ),
          onTap: () => onOpen(HomeAlertKind.salarySlips),
        ),
      if (hasError)
        _line(
          context,
          icon: Icons.cloud_off_outlined,
          color: scheme.error,
          text: context.tr(
            'Could not check documents, bills and salary slips. '
                'Pull down to try again.',
            'কাগজপত্র, বিল ও বেতনের স্লিপ দেখা যায়নি। আবার চেষ্টা '
                'করতে নিচে টানুন।',
          ),
          onTap: null,
        ),
    ];
    if (lines.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.notifications_outlined,
                  size: 20,
                  color: colors.upcoming,
                ),
                const SizedBox(width: 8),
                Text(
                  context.tr('Needs attention', 'খেয়াল করুন'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ...lines,
          ],
        ),
      ),
    );
  }

  Widget _line(
    BuildContext context, {
    required IconData icon,
    required Color color,
    required String text,
    required VoidCallback? onTap,
  }) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(icon, size: 22, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: theme.textTheme.titleSmall)),
            if (onTap != null)
              Icon(
                Icons.chevron_right,
                size: 20,
                color: theme.colorScheme.onSurfaceVariant,
              ),
          ],
        ),
      ),
    );
  }
}
