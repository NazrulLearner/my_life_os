import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/app_lock.dart';
import '../providers/app_lock_provider.dart';
import 'pin_entry_screen.dart';

/// Settings > App lock.
///
/// The lock is off until the owner turns it on here and chooses a PIN.
/// The forgotten-PIN warning and the backup reminder are shown before
/// the PIN is set, because there is no password reset: the only way
/// back in without the PIN (and without a working fingerprint) is
/// clearing the app data and restoring a backup.
class AppLockSettingsScreen extends ConsumerWidget {
  const AppLockSettingsScreen({super.key});

  Future<String?> _askPin(
    BuildContext context, {
    required String title,
    required String subtitle,
    String submitLabel = 'Continue',
    String? Function(String pin)? validate,
  }) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => PinEntryScreen(
          title: title,
          subtitle: subtitle,
          submitLabel: submitLabel,
          validate: validate,
        ),
      ),
    );
  }

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _enable(BuildContext context, WidgetRef ref) async {
    // Warn first, before any PIN exists: no reset, backup recommended.
    final understood = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Before you turn on app lock'),
        content: const Text(
          'Choose a PIN you will remember. There is no way to reset it.\n\n'
          'If you forget the PIN and fingerprint stops working, the only '
          'way back in is to clear the app data (or reinstall) and '
          'restore a backup.\n\n'
          'Please export a backup first, and keep it somewhere safe.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
              context.push(AppRoutes.backup);
            },
            child: const Text('Export backup first'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('I understand'),
          ),
        ],
      ),
    );
    if (understood != true || !context.mounted) return;

    final pin = await _askPin(
      context,
      title: 'Choose a PIN',
      subtitle: 'Choose a PIN of 4 to 6 digits that you will remember.',
      validate: PinRules.problem,
    );
    if (pin == null || !context.mounted) return;

    final again = await _askPin(
      context,
      title: 'Enter PIN again',
      subtitle: 'Enter the same PIN once more to be sure.',
      submitLabel: 'Turn on app lock',
      validate: (value) =>
          value == pin ? null : 'The PINs do not match. Please try again.',
    );
    if (again == null || !context.mounted) return;

    try {
      final biometricAvailable = await ref.read(
        biometricAvailableProvider.future,
      );
      await ref
          .read(appLockProvider.notifier)
          .enableWithPin(pin, biometric: biometricAvailable);
      if (!context.mounted) return;
      _showMessage(
        context,
        biometricAvailable
            ? 'App lock is on. Fingerprint unlock is on too — '
                  'test it with "Lock now".'
            : 'App lock is on. Test it with "Lock now".',
      );
    } catch (error) {
      if (!context.mounted) return;
      _showMessage(
        context,
        ErrorText.friendly(error, action: 'turn on app lock'),
      );
    }
  }

  Future<void> _disable(BuildContext context, WidgetRef ref) async {
    final pin = await _askPin(
      context,
      title: 'Enter your PIN',
      subtitle: 'Enter your current PIN to turn app lock off.',
      submitLabel: 'Turn off app lock',
    );
    if (pin == null || !context.mounted) return;
    final controller = ref.read(appLockProvider.notifier);
    if (!await controller.verifyPin(pin)) {
      if (context.mounted) _showMessage(context, 'Wrong PIN.');
      return;
    }
    await controller.disable();
    if (context.mounted) _showMessage(context, 'App lock is off.');
  }

  Future<void> _changePin(BuildContext context, WidgetRef ref) async {
    final current = await _askPin(
      context,
      title: 'Enter your PIN',
      subtitle: 'Enter your current PIN first.',
    );
    if (current == null || !context.mounted) return;
    final controller = ref.read(appLockProvider.notifier);
    if (!await controller.verifyPin(current)) {
      if (context.mounted) _showMessage(context, 'Wrong PIN.');
      return;
    }
    if (!context.mounted) return;
    final newPin = await _askPin(
      context,
      title: 'Choose a new PIN',
      subtitle: 'Choose a new PIN of 4 to 6 digits.',
      validate: PinRules.problem,
    );
    if (newPin == null || !context.mounted) return;
    final again = await _askPin(
      context,
      title: 'Enter new PIN again',
      subtitle: 'Enter the new PIN once more to be sure.',
      submitLabel: 'Save new PIN',
      validate: (value) =>
          value == newPin ? null : 'The PINs do not match. Please try again.',
    );
    if (again == null || !context.mounted) return;
    final ok = await controller.changePin(current, newPin);
    if (context.mounted) {
      _showMessage(context, ok ? 'PIN changed.' : 'Wrong PIN.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(appLockProvider);
    final settings = state.settings;
    final biometricAvailable = ref.watch(biometricAvailableProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('App lock')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Icon(
                    settings.lockArmed
                        ? Icons.lock_outline
                        : Icons.lock_open_outlined,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      settings.lockArmed
                          ? 'App lock is on. Your PIN'
                                '${settings.biometricEnabled ? ' or fingerprint' : ''} '
                                'is needed to open the app.'
                          : 'App lock is off. Anyone with your phone '
                                'can open the app and see your money.',
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!settings.lockArmed)
            FilledButton.icon(
              onPressed: () => _enable(context, ref),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Turn on app lock'),
            )
          else ...[
            ListTile(
              leading: const Icon(Icons.fingerprint),
              title: const Text('Fingerprint unlock'),
              subtitle: Text(
                biometricAvailable.when(
                  data: (available) => available
                      ? 'Use your fingerprint instead of typing the PIN'
                      : 'Not available on this phone, or no fingerprint '
                            'is set up in phone settings',
                  loading: () => 'Checking this phone...',
                  error: (_, _) => 'Not available on this phone',
                ),
              ),
              trailing: Switch(
                value:
                    settings.biometricEnabled &&
                    (biometricAvailable.value ?? false),
                onChanged: (biometricAvailable.value ?? false)
                    ? (value) =>
                          ref.read(appLockProvider.notifier).setBiometric(value)
                    : null,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.timer_outlined),
              title: const Text('Lock again'),
              subtitle: const Text(
                'How long the app can stay in the background '
                'before it asks for the PIN again',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final timeout in AutoLockTimeout.values)
                    ChoiceChip(
                      label: Text(timeout.label),
                      selected: settings.timeout == timeout,
                      onSelected: (_) => ref
                          .read(appLockProvider.notifier)
                          .setTimeout(timeout),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => ref.read(appLockProvider.notifier).lockNow(),
              icon: const Icon(Icons.lock_outline),
              label: const Text('Lock now (test it)'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _changePin(context, ref),
              icon: const Icon(Icons.pin_outlined),
              label: const Text('Change PIN'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _disable(context, ref),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              icon: const Icon(Icons.lock_open_outlined),
              label: const Text('Turn off app lock'),
            ),
          ],
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Please remember', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  const Text(
                    '• There is no PIN reset. If you forget the PIN and '
                    'fingerprint stops working, the only way back in is '
                    'to clear the app data (or reinstall) and restore '
                    'a backup.\n'
                    '• Export a backup before turning the lock on, and '
                    'keep the backup file private and safe.\n'
                    '• The PIN is not inside the backup. Restoring a '
                    'backup never changes your lock or PIN.',
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
