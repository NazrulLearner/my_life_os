import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';
import '../widgets/pin_pad.dart';

/// One PIN entry step (choose a PIN, repeat it, or enter the current
/// one). Pops with the entered PIN, or null if the owner backs out —
/// backing out never changes anything.
class PinEntryScreen extends StatefulWidget {
  const PinEntryScreen({
    super.key,
    required this.title,
    required this.subtitle,
    this.submitLabel = 'Continue',
    this.validate,
  });

  final String title;
  final String subtitle;
  final String submitLabel;

  /// Optional extra check; return a friendly problem to show, or null.
  final String? Function(String pin)? validate;

  @override
  State<PinEntryScreen> createState() => _PinEntryScreenState();
}

class _PinEntryScreenState extends State<PinEntryScreen> {
  String _pin = '';
  String? _message;

  void _submit() {
    final problem = widget.validate?.call(_pin);
    if (problem != null) {
      setState(() {
        _message = problem;
        _pin = '';
      });
      return;
    }
    Navigator.of(context).pop(_pin);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.subtitle,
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
                  submitLabel: widget.submitLabel == 'Continue'
                      ? context.tr('Continue', 'এগিয়ে যান')
                      : widget.submitLabel,
                  onChanged: (pin) => setState(() => _pin = pin),
                  onSubmit: _submit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
