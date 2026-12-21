import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../routing/app_routes.dart';
import '../../../app_lock/presentation/providers/app_lock_provider.dart';
import '../providers/settings_provider.dart';

/// Settings: notifications, and backup of all data.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final reminders = ref.watch(savingsReminderSettingsProvider);
    final lock = ref.watch(appLockProvider).settings;

    final status = reminders.when(
      data: (settings) =>
          settings.enabled ? 'On, every day at ${settings.timeLabel}' : 'Off',
      loading: () => '...',
      error: (_, _) => 'Could not load',
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(
              'Notifications',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Savings reminders'),
            subtitle: Text(status),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.savingsReminderSettings),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(
              'Security',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('App lock'),
            subtitle: Text(
              lock.lockArmed
                  ? 'On${lock.biometricEnabled ? ' (PIN + fingerprint)' : ' (PIN)'}'
                  : 'Off — PIN + fingerprint',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.appLock),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(
              'Data',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Backup'),
            subtitle: const Text('Export or restore all your data'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push(AppRoutes.backup),
          ),
        ],
      ),
    );
  }
}
