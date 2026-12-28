import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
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
        _show(
          context.tr(
            'Notifications are blocked, so the reminder stayed off.',
            'নোটিফিকেশন বন্ধ আছে, তাই রিমাইন্ডার চালু হয়নি।',
          ),
        );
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
      helpText: context.tr('Daily reminder time', 'দৈনিক রিমাইন্ডারের সময়'),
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
      appBar: AppBar(
        title: Text(context.tr('Savings reminders', 'সঞ্চয়ের রিমাইন্ডার')),
      ),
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
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (settings) {
          final blocked =
              permission == ReminderPermission.denied &&
              (settings.enabled || _askedAndDenied);
          return ListView(
            children: [
              SwitchListTile(
                title: Text(
                  context.tr(
                    'Daily savings reminder',
                    'দৈনিক সঞ্চয়ের রিমাইন্ডার',
                  ),
                ),
                subtitle: Text(
                  context.tr(
                    'One notification a day with how much to save for all '
                        'your goals together.',
                    'সব লক্ষ্য মিলিয়ে কত সঞ্চয় করতে হবে, তা নিয়ে '
                        'প্রতিদিন একটি নোটিফিকেশন।',
                  ),
                ),
                value: settings.enabled,
                onChanged: _busy ? null : _toggle,
              ),
              ListTile(
                enabled: !_busy,
                leading: const Icon(Icons.schedule),
                title: Text(context.tr('Reminder time', 'রিমাইন্ডারের সময়')),
                subtitle: Text(settings.timeLabel),
                trailing: const Icon(Icons.chevron_right),
                onTap: _busy ? null : () => _pickTime(settings),
              ),
              if (blocked)
                _PermissionCard(onAllow: _busy ? null : () => _toggle(true)),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                child: Text(
                  context.tr(
                    'The amounts are a plan only. Nothing is taken out of your '
                        'accounts. The reminder is refreshed whenever you open the '
                        'app or change a goal, so keep opening the app now and '
                        'then. Some phones (like Xiaomi) stop background '
                        'notifications unless you allow Autostart and set battery '
                        'saver to "No restrictions" for My Life OS.',
                    'পরিমাণগুলো শুধু একটি পরিকল্পনা। আপনার অ্যাকাউন্ট '
                        'থেকে কিছুই কাটা হয় না। অ্যাপ খুললে বা লক্ষ্য '
                        'বদলালে রিমাইন্ডার নতুন হয়, তাই মাঝে মাঝে অ্যাপ '
                        'খুলুন। কিছু ফোন (যেমন Xiaomi) ব্যাকগ্রাউন্ড '
                        'নোটিফিকেশন বন্ধ করে দেয়, যদি না Autostart অনুমতি '
                        'দেন এবং My Life OS-এর জন্য ব্যাটারি সেভার '
                        '"No restrictions"-এ রাখেন।',
                  ),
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
                Text(
                  context.tr(
                    'Notifications are blocked',
                    'নোটিফিকেশন বন্ধ আছে',
                  ),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Your phone is not allowing My Life OS to show notifications, '
                    'so no reminder can appear.\n\n'
                    'Tap "Allow notifications". If nothing appears, open your '
                    "phone's Settings > Apps > My Life OS > Notifications, turn "
                    'them on, then come back here.',
                'আপনার ফোন My Life OS-কে নোটিফিকেশন দেখাতে দিচ্ছে না, '
                    'তাই কোনো রিমাইন্ডার আসতে পারবে না।\n\n'
                    '"নোটিফিকেশন অনুমতি দিন"-এ ট্যাপ করুন। কিছু না এলে '
                    'ফোনের Settings > Apps > My Life OS > Notifications '
                    'খুলে চালু করুন, তারপর এখানে ফিরে আসুন।',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onAllow,
              child: Text(
                context.tr('Allow notifications', 'নোটিফিকেশন অনুমতি দিন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
