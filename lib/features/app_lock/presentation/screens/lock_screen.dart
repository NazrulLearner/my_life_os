import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../providers/app_lock_provider.dart';
import '../widgets/pin_pad.dart';

/// Full-screen PIN pad covering the app while it is locked.
/// Fingerprint is offered automatically when enabled; the PIN always
/// works as the fallback.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  String? _message;
  bool _busy = false;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Offer fingerprint straight away, once the first frame is up.
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    if (_busy) return;
    if (!ref.read(appLockProvider).settings.biometricEnabled) return;
    setState(() => _busy = true);
    await ref.read(appLockProvider.notifier).unlockWithBiometric();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final ok = await ref.read(appLockProvider.notifier).unlockWithPin(_pin);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!ok) {
        _pin = '';
        final state = ref.read(appLockProvider);
        final wait = state.lockoutRemaining(DateTime.now());
        _message = wait > Duration.zero
            ? 'Too many wrong tries. Please wait ${_waitLabel(wait)} '
                  'and try again.'
            : 'Wrong PIN. Please try again.';
      }
    });
  }

  String _waitLabel(Duration wait) {
    if (wait.inMinutes >= 1) {
      return '${wait.inMinutes} min ${wait.inSeconds % 60} sec';
    }
    return '${wait.inSeconds} seconds';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = ref.watch(appLockProvider);
    final wait = state.lockoutRemaining(DateTime.now());
    final waiting = wait > Duration.zero;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.lock_outline,
                  size: 56,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  AppConstants.appName,
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  waiting
                      ? 'Too many wrong tries. Please wait '
                            '${_waitLabel(wait)}.'
                      : 'Enter your PIN to unlock',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
                if (_message != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _message!,
                    style: TextStyle(color: theme.colorScheme.error),
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 32),
                PinPad(
                  pin: _pin,
                  enabled: !_busy && !waiting,
                  onChanged: (pin) => setState(() => _pin = pin),
                  onSubmit: _submit,
                  extraKey: state.settings.biometricEnabled
                      // No tooltip: this screen sits above the
                      // Navigator with no Overlay ancestor (see
                      // PinPad), and Tooltip would throw.
                      ? Semantics(
                          button: true,
                          label: 'Unlock with fingerprint',
                          child: IconButton(
                            onPressed: _busy ? null : _tryBiometric,
                            icon: const Icon(Icons.fingerprint, size: 36),
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
