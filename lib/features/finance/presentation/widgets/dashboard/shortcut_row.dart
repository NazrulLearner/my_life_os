import 'package:flutter/material.dart';

class DashboardShortcut {
  const DashboardShortcut(this.icon, this.label, this.onTap, {this.color});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// Icon tint; defaults to the theme primary.
  final Color? color;
}

/// Round shortcut buttons to the other Finance screens. More than
/// five wrap into two rows so labels stay readable on a phone.
class ShortcutRow extends StatelessWidget {
  const ShortcutRow({super.key, required this.items});

  final List<DashboardShortcut> items;

  @override
  Widget build(BuildContext context) {
    if (items.length <= 5) return _row(context, items);
    final split = (items.length + 1) ~/ 2;
    return Column(
      children: [
        _row(context, items.sublist(0, split)),
        _row(context, items.sublist(split)),
      ],
    );
  }

  Widget _row(BuildContext context, List<DashboardShortcut> rowItems) {
    final theme = Theme.of(context);
    return Row(
      children: [
        for (final item in rowItems)
          Expanded(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: item.onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: theme.colorScheme.primaryContainer,
                      foregroundColor: theme.colorScheme.onPrimaryContainer,
                      child: Icon(item.icon),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        item.label,
                        style: theme.textTheme.labelMedium,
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

/// A labeled group of shortcut tiles (Finance: Money / Daily life /
/// Reports). Two tiles per row, icon + short label, nothing else.
class ShortcutSection extends StatelessWidget {
  const ShortcutSection({super.key, required this.title, required this.items});

  final String title;
  final List<DashboardShortcut> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final tileWidth = (box.maxWidth - 12) / 2;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final item in items)
                  SizedBox(
                    width: tileWidth,
                    child: Card(
                      margin: EdgeInsets.zero,
                      elevation: 0,
                      color: scheme.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.5),
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: item.onTap,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 64),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: (item.color ?? scheme.primary)
                                        .withValues(alpha: 0.14),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    item.icon,
                                    size: 22,
                                    color: item.color ?? scheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    item.label,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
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
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
