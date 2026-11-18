import 'package:flutter/material.dart';

class DashboardShortcut {
  const DashboardShortcut(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// A row of round shortcut buttons to the other Finance screens.
class ShortcutRow extends StatelessWidget {
  const ShortcutRow({super.key, required this.items});

  final List<DashboardShortcut> items;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        for (final item in items)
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
                      child: Text(item.label, style: theme.textTheme.labelMedium),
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
