import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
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
        title: Text(
          dialogContext.tr(
            'Before you turn on app lock',
            'অ্যাপ লক চালু করার আগে',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'Choose a PIN you will remember. There is no way to reset it.\n\n'
                'If you forget the PIN and fingerprint stops working, the only '
                'way back in is to clear the app data (or reinstall) and '
                'restore a backup.\n\n'
                'Please export a backup first, and keep it somewhere safe.',
            'এমন PIN বেছে নিন যা মনে থাকবে। এটি রিসেট করার কোনো '
                'উপায় নেই।\n\n'
                'PIN ভুলে গেলে এবং ফিঙ্গারপ্রিন্ট কাজ না করলে, ফিরে '
                'আসার একমাত্র উপায় অ্যাপের ডেটা মুছে ফেলা (বা আবার '
                'ইনস্টল করা) এবং ব্যাকআপ ফেরত আনা।\n\n'
                'আগে একটি ব্যাকআপ রপ্তানি করুন এবং নিরাপদ জায়গায় রাখুন।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(dialogContext.tr('Not now', 'এখন নয়')),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop(false);
              context.push(AppRoutes.backup);
            },
            child: Text(
              dialogContext.tr(
                'Export backup first',
                'আগে ব্যাকআপ রপ্তানি করুন',
              ),
            ),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(dialogContext.tr('I understand', 'আমি বুঝেছি')),
          ),
        ],
      ),
    );
    if (understood != true || !context.mounted) return;

    final pin = await _askPin(
      context,
      title: context.tr('Choose a PIN', 'PIN বেছে নিন'),
      subtitle: context.tr(
        'Choose a PIN of 4 to 6 digits that you will remember.',
        'মনে থাকবে এমন 4 থেকে 6 সংখ্যার PIN বেছে নিন।',
      ),
      validate: (value) => _pinProblem(context, value),
    );
    if (pin == null || !context.mounted) return;

    final again = await _askPin(
      context,
      title: context.tr('Enter PIN again', 'PIN আবার দিন'),
      subtitle: context.tr(
        'Enter the same PIN once more to be sure.',
        'নিশ্চিত হতে একই PIN আবার দিন।',
      ),
      submitLabel: context.tr('Turn on app lock', 'অ্যাপ লক চালু করুন'),
      validate: (value) => value == pin
          ? null
          : context.tr(
              'The PINs do not match. Please try again.',
              'PIN দুটি মিলছে না। আবার চেষ্টা করুন।',
            ),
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
            ? context.tr(
                'App lock is on. Fingerprint unlock is on too — '
                    'test it with "Lock now".',
                'অ্যাপ লক চালু হয়েছে। ফিঙ্গারপ্রিন্ট আনলকও চালু '
                    'আছে — "এখনই লক করুন" দিয়ে পরীক্ষা করুন।',
              )
            : context.tr(
                'App lock is on. Test it with "Lock now".',
                'অ্যাপ লক চালু হয়েছে। "এখনই লক করুন" দিয়ে '
                    'পরীক্ষা করুন।',
              ),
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
      title: context.tr('Enter your PIN', 'আপনার PIN দিন'),
      subtitle: context.tr(
        'Enter your current PIN to turn app lock off.',
        'অ্যাপ লক বন্ধ করতে আপনার বর্তমান PIN দিন।',
      ),
      submitLabel: context.tr('Turn off app lock', 'অ্যাপ লক বন্ধ করুন'),
    );
    if (pin == null || !context.mounted) return;
    final controller = ref.read(appLockProvider.notifier);
    if (!await controller.verifyPin(pin)) {
      if (context.mounted)
        _showMessage(context, context.tr('Wrong PIN.', 'ভুল PIN।'));
      return;
    }
    await controller.disable();
    if (context.mounted) {
      _showMessage(
        context,
        context.tr('App lock is off.', 'অ্যাপ লক বন্ধ হয়েছে।'),
      );
    }
  }

  Future<void> _changePin(BuildContext context, WidgetRef ref) async {
    final current = await _askPin(
      context,
      title: context.tr('Enter your PIN', 'আপনার PIN দিন'),
      subtitle: context.tr(
        'Enter your current PIN first.',
        'আগে আপনার বর্তমান PIN দিন।',
      ),
    );
    if (current == null || !context.mounted) return;
    final controller = ref.read(appLockProvider.notifier);
    if (!await controller.verifyPin(current)) {
      if (context.mounted)
        _showMessage(context, context.tr('Wrong PIN.', 'ভুল PIN।'));
      return;
    }
    if (!context.mounted) return;
    final newPin = await _askPin(
      context,
      title: context.tr('Choose a new PIN', 'নতুন PIN বেছে নিন'),
      subtitle: context.tr(
        'Choose a new PIN of 4 to 6 digits.',
        '4 থেকে 6 সংখ্যার নতুন PIN বেছে নিন।',
      ),
      validate: (value) => _pinProblem(context, value),
    );
    if (newPin == null || !context.mounted) return;
    final again = await _askPin(
      context,
      title: context.tr('Enter new PIN again', 'নতুন PIN আবার দিন'),
      subtitle: context.tr(
        'Enter the new PIN once more to be sure.',
        'নিশ্চিত হতে নতুন PIN আবার দিন।',
      ),
      submitLabel: context.tr('Save new PIN', 'নতুন PIN সংরক্ষণ করুন'),
      validate: (value) => value == newPin
          ? null
          : context.tr(
              'The PINs do not match. Please try again.',
              'PIN দুটি মিলছে না। আবার চেষ্টা করুন।',
            ),
    );
    if (again == null || !context.mounted) return;
    final ok = await controller.changePin(current, newPin);
    if (context.mounted) {
      _showMessage(
        context,
        ok
            ? context.tr('PIN changed.', 'PIN বদলানো হয়েছে।')
            : context.tr('Wrong PIN.', 'ভুল PIN।'),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(appLockProvider);
    final settings = state.settings;
    final biometricAvailable = ref.watch(biometricAvailableProvider);

    return Scaffold(
      appBar: AppBar(title: Text(context.tr('App lock', 'অ্যাপ লক'))),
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
                          ? context.tr(
                              'App lock is on. Your PIN'
                                  '${settings.biometricEnabled ? ' or fingerprint' : ''} '
                                  'is needed to open the app.',
                              'অ্যাপ লক চালু আছে। অ্যাপ খুলতে আপনার PIN'
                                  '${settings.biometricEnabled ? ' বা ফিঙ্গারপ্রিন্ট' : ''} '
                                  'লাগবে।',
                            )
                          : context.tr(
                              'App lock is off. Anyone with your phone '
                                  'can open the app and see your money.',
                              'অ্যাপ লক বন্ধ আছে। আপনার ফোন যার হাতে '
                                  'থাকবে, সে অ্যাপ খুলে আপনার টাকার হিসাব '
                                  'দেখতে পারবে।',
                            ),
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
              label: Text(context.tr('Turn on app lock', 'অ্যাপ লক চালু করুন')),
            )
          else ...[
            ListTile(
              leading: const Icon(Icons.fingerprint),
              title: Text(
                context.tr('Fingerprint unlock', 'ফিঙ্গারপ্রিন্ট আনলক'),
              ),
              subtitle: Text(
                biometricAvailable.when(
                  data: (available) => available
                      ? context.tr(
                          'Use your fingerprint instead of typing the PIN',
                          'PIN লেখার বদলে ফিঙ্গারপ্রিন্ট ব্যবহার করুন',
                        )
                      : context.tr(
                          'Not available on this phone, or no fingerprint '
                              'is set up in phone settings',
                          'এই ফোনে পাওয়া যাচ্ছে না, অথবা ফোনের '
                              'সেটিংসে ফিঙ্গারপ্রিন্ট দেওয়া নেই',
                        ),
                  loading: () => context.tr(
                    'Checking this phone...',
                    'এই ফোন পরীক্ষা করা হচ্ছে...',
                  ),
                  error: (_, _) => context.tr(
                    'Not available on this phone',
                    'এই ফোনে পাওয়া যাচ্ছে না',
                  ),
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
              title: Text(context.tr('Lock again', 'আবার লক হবে')),
              subtitle: Text(
                context.tr(
                  'How long the app can stay in the background '
                      'before it asks for the PIN again',
                  'আবার PIN চাওয়ার আগে অ্যাপটি কতক্ষণ '
                      'ব্যাকগ্রাউন্ডে থাকতে পারবে',
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                children: [
                  for (final timeout in AutoLockTimeout.values)
                    ChoiceChip(
                      label: Text(_timeoutLabel(context, timeout)),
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
              label: Text(
                context.tr('Lock now (test it)', 'এখনই লক করুন (পরীক্ষা করুন)'),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _changePin(context, ref),
              icon: const Icon(Icons.pin_outlined),
              label: Text(context.tr('Change PIN', 'PIN বদলান')),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () => _disable(context, ref),
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.colorScheme.error,
              ),
              icon: const Icon(Icons.lock_open_outlined),
              label: Text(
                context.tr('Turn off app lock', 'অ্যাপ লক বন্ধ করুন'),
              ),
            ),
          ],
          const SizedBox(height: 24),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Please remember', 'মনে রাখুন'),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.tr(
                      '• There is no PIN reset. If you forget the PIN and '
                          'fingerprint stops working, the only way back in is '
                          'to clear the app data (or reinstall) and restore '
                          'a backup.\n'
                          '• Export a backup before turning the lock on, and '
                          'keep the backup file private and safe.\n'
                          '• The PIN is not inside the backup. Restoring a '
                          'backup never changes your lock or PIN.',
                      '• PIN রিসেটের কোনো উপায় নেই। PIN ভুলে গেলে '
                          'এবং ফিঙ্গারপ্রিন্ট কাজ না করলে, ফিরে আসার '
                          'একমাত্র উপায় অ্যাপের ডেটা মুছে ফেলা (বা আবার '
                          'ইনস্টল করা) এবং ব্যাকআপ ফেরত আনা।\n'
                          '• লক চালু করার আগে ব্যাকআপ রপ্তানি করুন এবং '
                          'ব্যাকআপ ফাইলটি গোপন ও নিরাপদ রাখুন।\n'
                          '• PIN ব্যাকআপের ভেতরে থাকে না। ব্যাকআপ ফেরত '
                          'আনলে আপনার লক বা PIN কখনো বদলায় না।',
                    ),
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

/// [AutoLockTimeout.label] (English in the domain) translated.
String _timeoutLabel(BuildContext context, AutoLockTimeout timeout) =>
    switch (timeout) {
      AutoLockTimeout.immediately => context.tr('Immediately', 'সঙ্গে সঙ্গে'),
      AutoLockTimeout.oneMinute => context.tr('After 1 minute', '1 মিনিট পর'),
      AutoLockTimeout.fiveMinutes => context.tr(
        'After 5 minutes',
        '5 মিনিট পর',
      ),
    };

/// [PinRules.problem] with its message translated. The domain returns
/// English only and is outside this screen, so the known messages are
/// matched here; an unknown message is shown as-is.
String? _pinProblem(BuildContext context, String pin) {
  final problem = PinRules.problem(pin);
  if (problem == null) return null;
  final String bangla;
  if (problem == 'Use ${PinRules.minLength} to ${PinRules.maxLength} digits.') {
    bangla =
        '${PinRules.minLength} থেকে ${PinRules.maxLength}টি সংখ্যা ব্যবহার করুন।';
  } else if (problem == 'Digits only, please.') {
    bangla = 'শুধু সংখ্যা দিন, অনুগ্রহ করে।';
  } else if (problem ==
      'That PIN is too easy to guess. '
          'Please do not use the same digit again and again.') {
    bangla = 'এই PIN অনুমান করা খুব সহজ। একই সংখ্যা বারবার ব্যবহার করবেন না।';
  } else if (problem ==
      'That PIN is too easy to guess. '
          'Please do not use digits in a straight line like 1234.') {
    bangla =
        'এই PIN অনুমান করা খুব সহজ। 1234-এর মতো সোজা লাইনে সংখ্যা '
        'ব্যবহার করবেন না।';
  } else {
    bangla = problem;
  }
  return context.tr(problem, bangla);
}
