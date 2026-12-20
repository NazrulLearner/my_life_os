import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/domain/budget.dart';
import '../../../finance/domain/savings_goal.dart';
import '../../../finance/presentation/widgets/dashboard/dashboard_section.dart';
import '../../domain/dashboard_stats.dart';

/// This month's budgets as progress bars (used / limit). Shown only
/// when budgets exist; over-budget is red.
class HomeBudgetsCard extends StatelessWidget {
  const HomeBudgetsCard({
    super.key,
    required this.summary,
    required this.onOpen,
  });

  final BudgetSummary summary;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final top = DashboardStats.topBudgets(summary.budgets);

    Color tone(Budget budget) {
      if (budget.isOver) return colors.expense;
      if (budget.percentUsed >= 80) return colors.upcoming;
      return theme.colorScheme.primary;
    }

    return DashboardCard(
      title: 'Budgets · ${summary.month.label}',
      icon: Icons.savings_outlined,
      actionLabel: 'Budgets',
      onAction: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < top.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == top.length - 1 ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          top[i].categoryName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                      Text(
                        '${Money.format(top[i].spentMinor)} of '
                        '${Money.format(top[i].amountMinor)}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${top[i].percentUsed}%',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: tone(top[i]),
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  DashboardBar(
                    value: top[i].progress,
                    color: tone(top[i]),
                    height: 8,
                  ),
                  if (top[i].isOver)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Over by ${Money.format(top[i].overMinor)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.expense,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (summary.budgets.length > top.length)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                '+ ${summary.budgets.length - top.length} more budgets',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Savings goals as progress rings (saved / target). Shown only when
/// active goals exist.
class HomeSavingsCard extends StatelessWidget {
  const HomeSavingsCard({super.key, required this.goals, required this.onOpen});

  /// Active goals, nearest deadline first (DashboardStats.topGoals).
  final List<SavingsGoal> goals;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final today = AppDates.today();

    return DashboardCard(
      title: 'Savings goals',
      icon: Icons.flag_outlined,
      actionLabel: 'Savings',
      onAction: onOpen,
      child: Column(
        children: [
          for (var i = 0; i < goals.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == goals.length - 1 ? 0 : 14),
              child: Row(
                children: [
                  _ProgressRing(
                    progress: goals[i].progress,
                    percent: goals[i].percent,
                    color: goals[i].isOverdue(today)
                        ? colors.expense
                        : theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          goals[i].name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '${Money.format(goals[i].savedMinor)} of '
                          '${Money.format(goals[i].targetMinor)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (goals[i].deadlineLabel(today) != null)
                          Text(
                            goals[i].deadlineLabel(today)!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: goals[i].isOverdue(today)
                                  ? colors.expense
                                  : theme.colorScheme.onSurfaceVariant,
                              fontWeight: goals[i].isOverdue(today)
                                  ? FontWeight.w700
                                  : null,
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// A hand-rolled progress ring with the percent in the middle.
class _ProgressRing extends StatelessWidget {
  const _ProgressRing({
    required this.progress,
    required this.percent,
    required this.color,
  });

  final double progress;
  final int percent;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'Savings goal $percent percent saved',
      child: SizedBox(
        width: 64,
        height: 64,
        child: Stack(
          alignment: Alignment.center,
          children: [
            CustomPaint(
              size: const Size(64, 64),
              painter: _RingPainter(
                progress: progress.clamp(0.0, 1.0),
                color: color,
                trackColor: color.withValues(alpha: 0.16),
              ),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$percent%',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
  });

  final double progress;
  final Color color;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = Offset.zero & size;
    final arcRect = rect.deflate(stroke / 2);
    final track = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    canvas.drawArc(arcRect, 0, math.pi * 2, false, track);
    if (progress <= 0) return;
    final arc = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(arcRect, -math.pi / 2, math.pi * 2 * progress, false, arc);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.trackColor != trackColor;
}

/// Money sent home this month: QAR sent, BDT received, how many sends
/// and how many have not arrived yet. Tapping opens Remittances.
class HomeRemittanceCard extends StatelessWidget {
  const HomeRemittanceCard({
    super.key,
    required this.monthLabel,
    required this.month,
    required this.onOpen,
    required this.onAdd,
  });

  final String monthLabel;
  final RemittanceMonth month;
  final VoidCallback onOpen;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);

    return DashboardCard(
      title: 'Remittance · $monthLabel',
      icon: Icons.send_outlined,
      actionLabel: 'Open',
      onAction: onOpen,
      child: month.isEmpty
          ? DashboardEmpty(
              message: 'No money sent home yet this month.',
              buttonLabel: 'Send remittance',
              onPressed: onAdd,
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _Amount(
                        label: 'Sent',
                        value: Money.format(month.sentMinor),
                      ),
                    ),
                    Expanded(
                      child: _Amount(
                        label: 'Received at home',
                        value: Money.format(
                          month.receivedMinor,
                          currency: 'BDT',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  [
                    '${month.count} ${month.count == 1 ? 'send' : 'sends'}',
                    if (month.feeMinor > 0)
                      'fees ${Money.format(month.feeMinor)}',
                    if (month.pendingCount > 0)
                      '${month.pendingCount} not received yet',
                  ].join(' · '),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: month.pendingCount > 0
                        ? colors.upcoming
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: month.pendingCount > 0 ? FontWeight.w700 : null,
                  ),
                ),
              ],
            ),
    );
  }
}

class _Amount extends StatelessWidget {
  const _Amount({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
