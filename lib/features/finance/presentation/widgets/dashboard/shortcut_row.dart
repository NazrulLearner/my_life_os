import 'package:flutter/material.dart';

class DashboardShortcut {
  const DashboardShortcut(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback onTap;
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
