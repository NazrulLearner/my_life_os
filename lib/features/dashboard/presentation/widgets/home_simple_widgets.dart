import 'package:flutter/material.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/money.dart';
import '../../../finance/domain/finance_transaction.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../domain/home_summary.dart';
import '../../../../core/i18n/language_scope.dart';

/// Calm home pieces (2026-12-22 simplification): four big quick
/// actions, one Today card, a 2-column "More" tile grid and three
/// compact recent rows. Details live one tap away on the existing
/// screens; nothing here stores or changes data.

class HomeQuickAction {
  const HomeQuickAction(this.icon, this.label, this.color, this.onTap);

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;
}

/// Four large icon buttons: Expense, Income, Task, Remittance.
class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key, required this.items});

  final List<HomeQuickAction> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: item.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  children: [
                    Container(
                      width: 60,
                      height: 60,
                      decoration: BoxDecoration(
                        color: item.color.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(item.icon, size: 28, color: item.color),
                    ),
                    const SizedBox(height: 8),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.label,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// "Today": only what needs attention, one short line each. When
/// there is nothing, one calm line instead of an empty card stack.
class HomeTodayCard extends StatelessWidget {
  const HomeTodayCard({
    super.key,
    required this.lines,
    required this.onOpen,
    this.hasError = false,
  });

  final List<TodayLine> lines;
  final ValueChanged<TodayKind> onOpen;

  /// A provider failed: say so plainly instead of "all clear".
  final bool hasError;

  IconData _icon(TodayKind kind) => switch (kind) {
    TodayKind.task => Icons.checklist_outlined,
    TodayKind.recurring => Icons.repeat_outlined,
    TodayKind.duty => Icons.work_outline,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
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
                Icon(Icons.wb_sunny_outlined, size: 20, color: scheme.primary),
                const SizedBox(width: 8),
                Text(
                  context.tr('Today', 'আজ'),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (lines.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Icon(
                      hasError
                          ? Icons.cloud_off_outlined
                          : Icons.check_circle_outline,
                      size: 22,
                      color: hasError
                          ? scheme.error
                          : FinanceColors.of(context).income,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        hasError
                            ? context.tr(
                                'Could not load. Pull down to try again.',
                                'লোড করা যায়নি। নিচে টেনে আবার চেষ্টা করুন।',
                              )
                            : context.tr('All clear today', 'আজ সব ঠিক আছে'),
                        style: theme.textTheme.titleSmall,
                      ),
                    ),
                  ],
                ),
              )
            else
              for (final line in lines)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => onOpen(line.kind),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      children: [
                        Icon(
                          _icon(line.kind),
                          size: 22,
                          color: line.urgent ? scheme.error : scheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            line.text,
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: line.urgent ? scheme.error : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.chevron_right,
                          size: 20,
                          color: scheme.outline,
                        ),
                      ],
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class HomeTile {
  const HomeTile({
    required this.icon,
    required this.label,
    required this.summary,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;

  /// One short live line, or a plain descriptor when empty.
  final String summary;
  final Color color;
  final VoidCallback onTap;
}

/// "More": everything else as a clean 2-column icon tile grid.
class HomeMoreTiles extends StatelessWidget {
  const HomeMoreTiles({super.key, required this.tiles});

  final List<HomeTile> tiles;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.tr('More', 'আরও'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, box) {
            // At startup the viewport can report width 0 for a frame;
            // never hand SizedBox a negative width.
            final tileWidth = ((box.maxWidth - 12) / 2).clamp(
              0.0,
              double.infinity,
            );
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: tileWidth,
                    child: _Tile(tile: tile),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.tile});

  final HomeTile tile;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: tile.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 104),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: tile.color.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(tile.icon, size: 24, color: tile.color),
                ),
                const SizedBox(height: 10),
                Text(
                  tile.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tile.summary,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Latest three transactions, compact. The full list is one tap away.
class HomeRecentRows extends StatelessWidget {
  const HomeRecentRows({
    super.key,
    required this.recent,
    required this.onOpenAll,
    required this.onOpenTransaction,
  });

  /// At most three, already trimmed by the caller.
  final List<FinanceTransaction> recent;
  final VoidCallback onOpenAll;
  final ValueChanged<FinanceTransaction> onOpenTransaction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                context.tr('Recent', 'সাম্প্রতিক'),
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            TextButton(
              onPressed: onOpenAll,
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              child: Text(context.tr('View all', 'সব দেখুন')),
            ),
          ],
        ),
        if (recent.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              context.tr('No transactions yet', 'এখনো কোনো লেনদেন নেই'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final item in recent)
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => onOpenTransaction(item),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: _color(
                        colors,
                        item.type,
                      ).withValues(alpha: 0.14),
                      foregroundColor: _color(colors, item.type),
                      child: Icon(item.type.icon, size: 18),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.type == TransactionType.transfer
                                ? context.tr('Transfer', 'স্থানান্তর')
                                : item.type.isLoan
                                ? context.tr('Dena-Paona', 'দেনা-পাওনা')
                                : item.type.isAdjustment
                                ? context.tr('Cash milano', 'ক্যাশ মিলানো')
                                : (item.categoryName ??
                                      context.tr(
                                        'No category',
                                        'কোনো বিভাগ নেই',
                                      )),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall,
                          ),
                          Text(
                            AppDates.display(item.occurredOn),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${_sign(item.type)}${Money.format(item.amountMinor)}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: _color(colors, item.type),
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Color _color(FinanceColors colors, TransactionType type) => switch (type) {
    TransactionType.income => colors.income,
    TransactionType.expense => colors.expense,
    TransactionType.transfer => colors.transfer,
    // Loan money uses the transfer colour: it moves the balance
    // but is neither income nor expense.
    TransactionType.loanOut => colors.transfer,
    TransactionType.loanIn => colors.transfer,
    TransactionType.adjustmentIn => colors.transfer,
    TransactionType.adjustmentOut => colors.transfer,
  };

  String _sign(TransactionType type) => switch (type) {
    TransactionType.income => '+',
    TransactionType.expense => '-',
    TransactionType.transfer => '',
    TransactionType.loanOut => '-',
    TransactionType.loanIn => '+',
    TransactionType.adjustmentIn => '+',
    TransactionType.adjustmentOut => '-',
  };
}
