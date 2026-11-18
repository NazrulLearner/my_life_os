import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../shared/services/reminder_scheduler.dart';
import '../../../finance/data/savings_reminder_service.dart';
import '../../../finance/presentation/providers/savings_reminder_provider.dart';
import '../../domain/savings_reminder_settings.dart';
import '../providers/settings_provider.dart';

/// Settings > Notifications > Savings reminders.
/// The ONE place where the daily savings reminder is switched on or off.
class SavingsReminderSettingsScreen extends ConsumerStatefulWidget {
  const SavingsReminderSettingsScreen({super.key});

  @override
  ConsumerState<SavingsReminderSettingsScreen> createState() =>
      _SavingsReminderSettingsScreenState();
}

class _SavingsReminderSettingsScreenState
    extends ConsumerState<SavingsReminderSettingsScreen>
    with WidgetsBindingObserver {
  bool _busy = false;

  /// True after the person said "no" to the phone's permission question.
  bool _askedAndDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Coming back from the phone's Settings app: check the permission again.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(notificationPermissionProvider);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Runs a change, then refreshes what the screen shows.
  Future<void> _run(Future<ReminderSyncResult> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await action();
      _askedAndDenied = result == ReminderSyncResult.permissionDenied;
      if (_askedAndDenied) {
        _show('Notifications are blocked, so the reminder stayed off.');
      }
    } catch (error) {
      _show(ErrorText.friendly(error, action: 'change the reminder'));
    } finally {
      ref.invalidate(savingsReminderSettingsProvider);
      ref.invalidate(notificationPermissionProvider);
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool value) {
    final service = ref.read(savingsReminderServiceProvider);
    return _run(() => service.setEnabled(value));
  }

  Future<void> _pickTime(SavingsReminderSettings settings) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: settings.hour, minute: settings.minute),
      helpText: 'Daily reminder time',
    );
    if (picked == null || !mounted) return;
    final service = ref.read(savingsReminderServiceProvider);
    await _run(() => service.setTime(picked.hour, picked.minute));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settingsAsync = ref.watch(savingsReminderSettingsProvider);
    final permission = ref.watch(notificationPermissionProvider).value;

    return Scaffold(
      appBar: AppBar(title: const Text('Savings reminders')),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ErrorText.friendly(error, action: 'load the settings'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(savingsReminderSettingsProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (settings) {
          final blocked = permission == ReminderPermission.denied &&
              (settings.enabled || _askedAndDenied);
          return ListView(
            children: [
              SwitchListTile(
                title: const Text('Daily savings reminder'),
                subtitle: const Text(
                  'One notification a day with how much to save for all '
                  'your goals together.',
                ),
                value: settings.enabled,
                onChanged: _busy ? null : _toggle,
              ),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.schedule),
                title: const Text('Reminder time'),
                subtitle: Text(settings.timeLabel),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : () => _pickTime(settings),
              ),
              if (blocked) _PermissionCard(onAllow: _busy ? null : () => _toggle(true)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Text(
                  'The amounts are a plan only. Nothing is taken out of your '
                  'accounts. The reminder is refreshed whenever you open the '
                  'app or change a goal, so keep opening the app now and '
                  'then. Some phones (like Xiaomi) stop background '
                  'notifications unless you allow Autostart and set battery '
                  'saver to "No restrictions" for My Life OS.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.onAllow});

  final VoidCallback? onAllow;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final warning = FinanceColors.of(context).upcoming;

    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.notifications_off_outlined, color: warning),
                const SizedBox(width: 8),
                Text('Notifications are blocked',
                    style: theme.textTheme.titleSmall),
              ],
            ),
            const SizedBox(height: 8),
            const Text(
              'Your phone is not allowing My Life OS to show notifications, '
              'so no reminder can appear.\n\n'
              'Tap "Allow notifications". If nothing appears, open your '
              "phone's Settings > Apps > My Life OS > Notifications, turn "
              'them on, then come back here.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onAllow,
              child: const Text('Allow notifications'),
            ),
          ],
        ),
      ),
    );
  }
}
