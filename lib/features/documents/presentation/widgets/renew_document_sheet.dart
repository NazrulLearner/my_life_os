import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../data/document_repository.dart';
import '../../domain/life_document.dart';
import '../providers/document_provider.dart';
import 'document_widgets.dart';

/// Opens the renew form for [document] and returns true when a
/// renewal was saved. Renewing records history (previous expiry
/// -> new expiry, today); the caller refreshes its data.
Future<bool> showRenewDocumentSheet(
  BuildContext context,
  LifeDocument document,
) async {
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _RenewDocumentSheet(document: document),
  );
  return saved ?? false;
}

class _RenewDocumentSheet extends ConsumerStatefulWidget {
  const _RenewDocumentSheet({required this.document});

  final LifeDocument document;

  @override
  ConsumerState<_RenewDocumentSheet> createState() =>
      _RenewDocumentSheetState();
}

class _RenewDocumentSheetState extends ConsumerState<_RenewDocumentSheet> {
  final _noteController = TextEditingController();
  DateTime? _newExpiry;
  bool _isSaving = false;

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final document = widget.document;
    final now = DateTime.now();
    // Start a year past the current expiry (or from today):
    // most renewals add a year or more.
    final base = document.expiryOn == null
        ? now
        : AppDates.fromDb(document.expiryOn!);
    final initial = DateTime(base.year + 1, base.month, base.day);
    final first = document.expiryOn == null
        ? DateTime(2000)
        : AppDates.fromDb(AppDates.addDays(document.expiryOn!, 1));
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.isBefore(first) ? first : initial,
      firstDate: first,
      lastDate: DateTime(2100),
      helpText: context.tr('New expiry date', 'নতুন মেয়াদ শেষের তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _newExpiry = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _save() async {
    // Double-tap guard: one renewal can never be recorded twice.
    if (_isSaving) return;
    if (_newExpiry == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Please choose the new expiry date',
              'নতুন মেয়াদ শেষের তারিখ বেছে নিন',
            ),
          ),
        ),
      );
      return;
    }
    setState(() => _isSaving = true);
    try {
      await ref
          .read(documentRepositoryProvider)
          .renew(
            id: widget.document.id,
            newExpiryOn: AppDates.toDb(_newExpiry!),
            note: _noteController.text,
          );
      // A renewed document gets a fresh reminder; ask permission
      // now if it was never granted (never on app open).
      try {
        await ref.read(documentReminderServiceProvider).requestPermission();
      } catch (_) {
        // The in-app badge still shows; not fatal.
      }
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidDocumentException
                  ? error.message
                  : ErrorText.friendly(error, action: 'renew the document'),
              'নবায়ন সেভ করা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final document = widget.document;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          8,
          16,
          24 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.tr('Renew document', 'নথি নবায়ন করুন'),
              style: Theme.of(context).textTheme.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '${document.title} · ${document.holderName}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_busy_outlined),
              title: Text(context.tr('Current expiry', 'বর্তমান মেয়াদ শেষ')),
              subtitle: Text(
                document.expiryOn == null
                    ? context.tr('No expiry date', 'মেয়াদ শেষের তারিখ নেই')
                    : documentDateText(context, document.expiryOn),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_available_outlined),
              title: Text(context.tr('New expiry date', 'নতুন মেয়াদ শেষ')),
              subtitle: Text(
                _newExpiry == null
                    ? context.tr('Choose a date', 'তারিখ বেছে নিন')
                    : AppDates.display(_newExpiry!),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _isSaving ? null : _pickDate,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _noteController,
              enabled: !_isSaving,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.autorenew),
              label: Text(context.tr('Save renewal', 'নবায়ন সেভ করুন')),
            ),
          ],
        ),
      ),
    );
  }
}
