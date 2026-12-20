import 'package:flutter/material.dart';

import '../../domain/category_name.dart';

/// A small dialog that asks for a category name (new or renamed).
///
/// [submit] saves the name and returns an error message to show under the
/// box, or null when it worked. The dialog closes only when it worked, so a
/// duplicate name never loses what the person typed.
class CategoryNameDialog extends StatefulWidget {
  const CategoryNameDialog({
    super.key,
    required this.title,
    required this.submit,
    this.initialName = '',
    this.actionLabel = 'Save',
  });

  final String title;
  final String initialName;
  final String actionLabel;
  final Future<String?> Function(String name) submit;

  /// Returns true when a category was saved, otherwise null/false.
  static Future<bool?> show(
    BuildContext context, {
    required String title,
    required Future<String?> Function(String name) submit,
    String initialName = '',
    String actionLabel = 'Save',
  }) {
    return showDialog<bool>(
      context: context,
      builder: (_) => CategoryNameDialog(
        title: title,
        submit: submit,
        initialName: initialName,
        actionLabel: actionLabel,
      ),
    );
  }

  @override
  State<CategoryNameDialog> createState() => _CategoryNameDialogState();
}

class _CategoryNameDialogState extends State<CategoryNameDialog> {
  late final TextEditingController _controller;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final invalid = CategoryName.validate(_controller.text);
    if (invalid != null) {
      setState(() => _error = invalid);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final message = await widget.submit(_controller.text);
    if (!mounted) return;
    if (message == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _saving = false;
        _error = message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        enabled: !_saving,
        maxLength: CategoryName.maxLength + 10,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: 'Category name',
          hintText: 'For example: Dorji tailoring',
          errorText: _error,
          errorMaxLines: 3,
          counterText: '',
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }
}
