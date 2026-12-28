import 'package:flutter/material.dart';

import '../../../../core/i18n/language_scope.dart';

/// Minimum length for a backup export password (his choice: 6).
const int backupPasswordMinLength = 6;

/// Password field with a show/hide eye toggle.
///
/// Used for the backup export password, its confirmation, and the
/// restore unlock prompt, so he can check what he typed before
/// locking (or unlocking) a backup file.
class PasswordTextField extends StatefulWidget {
  const PasswordTextField({
    super.key,
    required this.controller,
    required this.labelText,
    this.helperText,
    this.autofillHints,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String labelText;
  final String? helperText;
  final Iterable<String>? autofillHints;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  State<PasswordTextField> createState() => _PasswordTextFieldState();
}

class _PasswordTextFieldState extends State<PasswordTextField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: widget.controller,
      obscureText: !_visible,
      autofocus: widget.autofocus,
      autofillHints: widget.autofillHints,
      onSubmitted: widget.onSubmitted,
      decoration: InputDecoration(
        labelText: widget.labelText,
        helperText: widget.helperText,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          icon: Icon(_visible ? Icons.visibility_off : Icons.visibility),
          tooltip: _visible
              ? context.tr('Hide password', 'পাসওয়ার্ড লুকান')
              : context.tr('Show password', 'পাসওয়ার্ড দেখান'),
          onPressed: () => setState(() => _visible = !_visible),
        ),
      ),
    );
  }
}
