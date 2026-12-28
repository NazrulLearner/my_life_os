import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../domain/app_lock.dart';

/// Big friendly numeric pad with dots, shared by the lock screen and
/// the PIN setup screens. Calls [onChanged] as digits are typed and
/// [onSubmit] when the owner taps the tick (enabled from 4 digits).
class PinPad extends StatelessWidget {
  const PinPad({
    super.key,
    required this.pin,
    required this.onChanged,
    required this.onSubmit,
    this.enabled = true,
    this.extraKey,
    this.submitLabel = 'Unlock',
  });

  final String pin;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmit;
  final bool enabled;

  /// Optional bottom-left key, e.g. a fingerprint button.
  final Widget? extraKey;
  final String submitLabel;

  void _digit(String digit) {
    if (!enabled || pin.length >= PinRules.maxLength) return;
    onChanged(pin + digit);
  }

  void _backspace() {
    if (!enabled || pin.isEmpty) return;
    onChanged(pin.substring(0, pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: context.tr(
            '${pin.length} digits entered',
            '${pin.length}টি সংখ্যা দেওয়া হয়েছে',
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < PinRules.maxLength; i++)
                Container(
                  width: 14,
                  height: 14,
                  margin: const EdgeInsets.symmetric(horizontal: 6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < pin.length
                        ? theme.colorScheme.primary
                        : theme.colorScheme.surfaceContainerHighest,
                    border: Border.all(color: theme.colorScheme.outline),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (final d in row) _key(context, d)],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 84,
              height: 72,
              child: extraKey ?? const SizedBox.shrink(),
            ),
            _key(context, '0'),
            SizedBox(
              width: 84,
              height: 72,
              // No tooltip: the lock screen is drawn above the
              // Navigator (MaterialApp.builder), where there is no
              // Overlay ancestor and Tooltip throws "No Overlay
              // widget found", painting a red error box here.
              child: Semantics(
                button: true,
                label: context.tr('Delete digit', 'সংখ্যা মুছুন'),
                child: IconButton(
                  onPressed: enabled && pin.isNotEmpty ? _backspace : null,
                  icon: const Icon(Icons.backspace_outlined, size: 28),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: enabled && pin.length >= PinRules.minLength
              ? onSubmit
              : null,
          icon: const Icon(Icons.lock_open_outlined),
          label: Text(
            // The default label is translated here; callers pass an
            // already-translated label.
            submitLabel == 'Unlock'
                ? context.tr('Unlock', 'আনলক করুন')
                : submitLabel,
          ),
        ),
      ],
    );
  }

  Widget _key(BuildContext context, String digit) {
    return SizedBox(
      width: 84,
      height: 72,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: OutlinedButton(
          onPressed: enabled ? () => _digit(digit) : null,
          style: OutlinedButton.styleFrom(
            shape: const CircleBorder(),
            padding: EdgeInsets.zero,
          ),
          child: Text(digit, style: Theme.of(context).textTheme.headlineSmall),
        ),
      ),
    );
  }
}
