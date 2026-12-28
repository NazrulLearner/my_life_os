import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../data/document_repository.dart';
import '../../domain/life_document.dart';
import '../providers/document_provider.dart';
import '../widgets/document_widgets.dart';

/// Add a document, or edit one's details.
///
/// Editing never writes renewal history — even when the expiry
/// date changes here, it only corrects the date (the form says
/// so). A real renewal goes through the Renew action, which
/// records the old and new expiry dates. The full document
/// number is shown only in this form; everywhere else it is
/// masked to the last 4.
class DocumentFormScreen extends ConsumerStatefulWidget {
  const DocumentFormScreen({super.key, this.document});

  final LifeDocument? document;

  @override
  ConsumerState<DocumentFormScreen> createState() => _DocumentFormScreenState();
}

class _DocumentFormScreenState extends ConsumerState<DocumentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _typeLabelController;
  late final TextEditingController _holderController;
  late final TextEditingController _numberController;
  late final TextEditingController _remindController;
  late final TextEditingController _noteController;

  DocumentType _type = DocumentType.qid;
  DateTime? _issuedOn;
  DateTime? _expiryOn;
  bool _isSaving = false;

  bool get _isEditing => widget.document != null;

  @override
  void initState() {
    super.initState();
    final document = widget.document;
    _titleController = TextEditingController(text: document?.title ?? '');
    _typeLabelController = TextEditingController(
      text: document?.typeLabel ?? '',
    );
    _holderController = TextEditingController(text: document?.holderName ?? '');
    _numberController = TextEditingController(
      text: document?.documentNumber ?? '',
    );
    _remindController = TextEditingController(
      text: '${document?.remindDaysBefore ?? 30}',
    );
    _noteController = TextEditingController(text: document?.note ?? '');
    _type = document?.type ?? DocumentType.qid;
    _issuedOn = document?.issuedOn == null
        ? null
        : AppDates.fromDb(document!.issuedOn!);
    _expiryOn = document?.expiryOn == null
        ? null
        : AppDates.fromDb(document!.expiryOn!);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _typeLabelController.dispose();
    _holderController.dispose();
    _numberController.dispose();
    _remindController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickIssued() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _issuedOn ?? DateTime.now(),
      firstDate: DateTime(1950),
      lastDate: DateTime(2100),
      helpText: context.tr('Issue date', 'ইস্যু তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _issuedOn = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _expiryOn ?? DateTime(now.year + 1, now.month, now.day),
      // An already-expired document must still be recordable,
      // so past dates are allowed; the repository checks
      // expiry >= issue.
      firstDate: DateTime(1950),
      lastDate: DateTime(2100),
      helpText: context.tr('Expiry date', 'মেয়াদ শেষের তারিখ'),
    );
    if (picked != null) {
      setState(
        () => _expiryOn = DateTime(picked.year, picked.month, picked.day),
      );
    }
  }

  Future<void> _save() async {
    // Double-tap guard: a second tap while saving does nothing,
    // so one document can never be saved twice.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    final remindDays = int.tryParse(_remindController.text.trim());
    if (remindDays == null) return;

    setState(() => _isSaving = true);
    try {
      final repository = ref.read(documentRepositoryProvider);
      final issuedOn = _issuedOn == null ? null : AppDates.toDb(_issuedOn!);
      final expiryOn = _expiryOn == null ? null : AppDates.toDb(_expiryOn!);
      if (_isEditing) {
        await repository.update(
          id: widget.document!.id,
          title: _titleController.text,
          type: _type,
          typeLabel: _typeLabelController.text,
          holderName: _holderController.text,
          documentNumber: _numberController.text,
          issuedOn: issuedOn,
          expiryOn: expiryOn,
          remindDaysBefore: remindDays,
          note: _noteController.text,
        );
      } else {
        await repository.add(
          title: _titleController.text,
          type: _type,
          typeLabel: _typeLabelController.text,
          holderName: _holderController.text,
          documentNumber: _numberController.text,
          issuedOn: issuedOn,
          expiryOn: expiryOn,
          remindDaysBefore: remindDays,
          note: _noteController.text,
        );
      }
      // A document with an expiry gets a phone reminder; ask
      // permission now (only when he saves such a document,
      // never on app open).
      if (expiryOn != null) {
        try {
          await ref.read(documentReminderServiceProvider).requestPermission();
        } catch (_) {
          // The in-app badge still shows; not fatal.
        }
      }
      refreshDocumentsData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.tr('Document saved', 'নথি সেভ হয়েছে'))),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidDocumentException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the document'),
              'নথি সেভ করা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit document', 'নথি বদলান')
              : context.tr('Add document', 'নথি যোগ করুন'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            TextFormField(
              controller: _titleController,
              enabled: !_isSaving,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.tr('Title', 'শিরোনাম'),
                hintText: context.tr(
                  'e.g. My QID, Wife\'s passport',
                  'যেমন: আমার কিউআইডি',
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (value) => (value ?? '').trim().isEmpty
                  ? context.tr('Enter a title', 'শিরোনাম লিখুন')
                  : null,
            ),
            const SizedBox(height: 20),
            DropdownButtonFormField<DocumentType>(
              initialValue: _type,
              decoration: InputDecoration(
                labelText: context.tr('Type', 'ধরন'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final type in DocumentType.values)
                  DropdownMenuItem(
                    value: type,
                    child: Text(documentTypePresetLabel(context, type)),
                  ),
              ],
              onChanged: _isSaving
                  ? null
                  : (value) {
                      if (value != null) setState(() => _type = value);
                    },
            ),
            if (_type == DocumentType.other) ...[
              const SizedBox(height: 20),
              TextFormField(
                controller: _typeLabelController,
                enabled: !_isSaving,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: context.tr('Document type', 'নথির ধরন'),
                  hintText: context.tr(
                    'e.g. Birth certificate',
                    'যেমন: জন্ম নিবন্ধন',
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) =>
                    _type == DocumentType.other && (value ?? '').trim().isEmpty
                    ? context.tr('Write the document type', 'নথির ধরন লিখুন')
                    : null,
              ),
            ],
            const SizedBox(height: 20),
            TextFormField(
              controller: _holderController,
              enabled: !_isSaving,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.tr('Holder name', 'যার নথি'),
                border: const OutlineInputBorder(),
              ),
              validator: (value) => (value ?? '').trim().isEmpty
                  ? context.tr(
                      'Enter whose document this is',
                      'যার নথি, তার নাম লিখুন',
                    )
                  : null,
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _numberController,
              enabled: !_isSaving,
              decoration: InputDecoration(
                labelText: context.tr(
                  'Document number (optional)',
                  'নথির নম্বর (ঐচ্ছিক)',
                ),
                helperText: context.tr(
                  'Shown masked (last 4 only) everywhere except here.',
                  'এখানে ছাড়া সব জায়গায় ঢাকা (শেষ ৪টি) দেখানো হয়।',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_outlined),
              title: Text(
                context.tr('Issue date (optional)', 'ইস্যু তারিখ (ঐচ্ছিক)'),
              ),
              subtitle: Text(
                _issuedOn == null
                    ? context.tr('Not set', 'দেওয়া নেই')
                    : AppDates.display(_issuedOn!),
              ),
              trailing: _issuedOn == null
                  ? const Icon(Icons.edit_outlined)
                  : IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr(
                        'Clear issue date',
                        'ইস্যু তারিখ মুছুন',
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => setState(() => _issuedOn = null),
                    ),
              onTap: _isSaving ? null : _pickIssued,
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_busy_outlined),
              title: Text(
                context.tr(
                  'Expiry date (optional)',
                  'মেয়াদ শেষের তারিখ (ঐচ্ছিক)',
                ),
              ),
              subtitle: Text(
                _expiryOn == null
                    ? context.tr('No expiry date', 'মেয়াদ শেষের তারিখ নেই')
                    : AppDates.display(_expiryOn!),
              ),
              trailing: _expiryOn == null
                  ? const Icon(Icons.edit_outlined)
                  : IconButton(
                      icon: const Icon(Icons.close),
                      tooltip: context.tr(
                        'Clear expiry date',
                        'মেয়াদ শেষের তারিখ মুছুন',
                      ),
                      onPressed: _isSaving
                          ? null
                          : () => setState(() => _expiryOn = null),
                    ),
              onTap: _isSaving ? null : _pickExpiry,
            ),
            if (_isEditing)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  context.tr(
                    'Changing the expiry date here only corrects it '
                        'and adds no renewal history. For a real '
                        'renewal, use Renew on the document page so '
                        'the old and new dates are recorded.',
                    'এখানে মেয়াদ শেষের তারিখ বদলালে শুধু তারিখটাই '
                        'ঠিক হবে, নবায়নের ইতিহাস যোগ হবে না। আসল '
                        'নবায়নের জন্য নথির পেজে “নবায়ন করুন” ব্যবহার '
                        'করুন, যাতে পুরনো ও নতুন তারিখ লেখা থাকে।',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _remindController,
              enabled: !_isSaving,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: context.tr(
                  'Remind days before expiry',
                  'মেয়াদ শেষের কত দিন আগে মনে করিয়ে দেবে',
                ),
                helperText: context.tr(
                  '0 = on the expiry day. Between 0 and 365.',
                  '০ = মেয়াদ শেষের দিনে। ০ থেকে ৩৬৫-এর মধ্যে।',
                ),
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                final days = int.tryParse((value ?? '').trim());
                if (days == null || days < 0 || days > 365) {
                  return context.tr(
                    'Enter a number between 0 and 365',
                    '০ থেকে ৩৬৫-এর মধ্যে সংখ্যা লিখুন',
                  );
                }
                return null;
              },
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _noteController,
              enabled: !_isSaving,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 28),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: _isSaving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.check),
              label: Text(
                _isEditing
                    ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                    : context.tr('Save document', 'সেভ করুন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
