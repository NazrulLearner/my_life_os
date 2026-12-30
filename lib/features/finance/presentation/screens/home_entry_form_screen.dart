import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/home_ledger_repository.dart';
import '../../domain/home_ledger.dart';
import '../providers/home_ledger_provider.dart';
import '../widgets/home_ledger_widgets.dart';

/// Add or edit a barir hishab entry (BDT, home book only).
///
/// A remittance-linked entry opens in note-only mode: amount,
/// date, member and category mirror the remittance and are
/// shown locked, with directions to edit the remittance (the
/// repository refuses mirror changes too).
class HomeEntryFormScreen extends ConsumerStatefulWidget {
  const HomeEntryFormScreen({super.key, this.entry, this.initialKind});

  final HomeEntry? entry;
  final HomeEntryKind? initialKind;

  @override
  ConsumerState<HomeEntryFormScreen> createState() =>
      _HomeEntryFormScreenState();
}

class _HomeEntryFormScreenState extends ConsumerState<HomeEntryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _memberController;
  late final TextEditingController _noteController;

  late HomeEntryKind _kind;
  late String _categoryCode;
  late DateTime _date;
  bool _isSaving = false;

  bool get _isEditing => widget.entry != null;
  bool get _isLinked => widget.entry?.isRemittanceLinked ?? false;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _kind = entry?.kind ?? widget.initialKind ?? HomeEntryKind.expense;
    _categoryCode =
        entry?.categoryCode ?? HomeCategory.forKind(_kind).first.code;
    _amountController = TextEditingController(
      text: entry == null ? '' : Money.toPlainText(entry.amountMinor),
    );
    _memberController = TextEditingController(text: entry?.memberName ?? '');
    _noteController = TextEditingController(text: entry?.note ?? '');
    _date = entry == null ? DateTime.now() : AppDates.fromDb(entry.occurredOn);
  }

  @override
  void dispose() {
    _amountController.dispose();
    _memberController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  void _changeKind(HomeEntryKind kind) {
    setState(() {
      _kind = kind;
      if (!HomeCategory.isValidFor(_categoryCode, kind)) {
        _categoryCode = HomeCategory.forKind(kind).first.code;
      }
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      // Home money has already moved: no future dates.
      lastDate: DateTime.now(),
      helpText: context.tr('Date', 'তারিখ'),
    );
    if (picked != null) {
      setState(() => _date = DateTime(picked.year, picked.month, picked.day));
    }
  }

  Future<void> _save() async {
    // Double-tap guard: one tap, one entry.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = Money.parseToMinor(_amountController.text.trim());
    if (amountMinor == null || amountMinor <= 0) return;

    setState(() => _isSaving = true);
    try {
      final repository = ref.read(homeLedgerRepositoryProvider);
      if (_isEditing) {
        await repository.updateEntry(
          id: widget.entry!.id,
          kind: _kind,
          categoryCode: _categoryCode,
          memberName: _memberController.text,
          amountMinor: amountMinor,
          occurredOn: AppDates.toDb(_date),
          note: _noteController.text,
        );
      } else {
        await repository.addEntry(
          kind: _kind,
          categoryCode: _categoryCode,
          memberName: _memberController.text,
          amountMinor: amountMinor,
          occurredOn: AppDates.toDb(_date),
          note: _noteController.text,
        );
      }
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Barir hishab saved', 'বাড়ির হিসাব সেভ হয়েছে'),
          ),
        ),
      );
      context.pop();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidHomeLedgerException
                  ? error.message
                  : ErrorText.friendly(error, action: 'save the entry'),
              'এন্ট্রিটি সেভ করা যায়নি। আবার চেষ্টা করুন।',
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
    final theme = Theme.of(context);
    final overview = ref.watch(homeLedgerOverviewProvider);
    final pastMembers = overview.value?.pastMembers ?? const <String>[];
    final categories = HomeCategory.forKind(_kind);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit home entry', 'বাড়ির এন্ট্রি বদলান')
              : context.tr('Add home entry', 'বাড়ির এন্ট্রি যোগ করুন'),
        ),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            const HomeSeparateBanner(),
            const SizedBox(height: 16),
            if (_isLinked) ...[
              Container(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                decoration: BoxDecoration(
                  color: theme.colorScheme.tertiaryContainer.withValues(
                    alpha: 0.55,
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.lock_outline,
                      size: 20,
                      color: theme.colorScheme.onTertiaryContainer,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.tr(
                          'This entry comes from a remittance. Its '
                              'amount, date and member follow the '
                              'remittance — edit the remittance to '
                              'correct them and this entry will '
                              'follow. Only the note can change here.',
                          'এই এন্ট্রি রেমিট্যান্স থেকে এসেছে। এর পরিমাণ, '
                              'তারিখ ও সদস্য রেমিট্যান্স অনুযায়ী থাকে — '
                              'ঠিক করতে রেমিট্যান্সটি বদলান, এই এন্ট্রিও '
                              'সেই অনুযায়ী বদলাবে। এখানে শুধু নোট '
                              'বদলানো যাবে।',
                        ),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            SegmentedButton<HomeEntryKind>(
              segments: [
                ButtonSegment(
                  value: HomeEntryKind.expense,
                  label: Text(context.tr('Expense', 'খরচ')),
                ),
                ButtonSegment(
                  value: HomeEntryKind.income,
                  label: Text(context.tr('Income', 'আয়')),
                ),
                ButtonSegment(
                  value: HomeEntryKind.opening,
                  label: Text(context.tr('Opening', 'শুরুর')),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: _isLinked
                  ? null
                  : (selection) => _changeKind(selection.first),
            ),
            if (_kind == HomeEntryKind.opening) ...[
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'Money already at home when this book starts. '
                      'It counts in the balance, but not as income.',
                  'এই খাতা শুরুর সময় বাড়িতে থাকা টাকা। এটি '
                      'ব্যালেন্সে যোগ হয়, কিন্তু আয় হিসেবে নয়।',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _amountController,
              enabled: !_isLinked,
              autofocus: !_isEditing,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
              ],
              decoration: InputDecoration(
                labelText: context.tr('Amount (BDT)', 'পরিমাণ (BDT)'),
                prefixText: 'BDT ',
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                final error = Money.validateAmountText(value);
                if (error == null) return null;
                return context.tr(error, 'সঠিক পরিমাণ লিখুন, যেমন 5000');
              },
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: categories.any((c) => c.code == _categoryCode)
                  ? _categoryCode
                  : categories.first.code,
              decoration: InputDecoration(
                labelText: context.tr('Category', 'ক্যাটাগরি'),
                border: const OutlineInputBorder(),
              ),
              items: [
                for (final category in categories)
                  DropdownMenuItem(
                    value: category.code,
                    child: Row(
                      children: [
                        Icon(homeCategoryIcon(category.code), size: 20),
                        const SizedBox(width: 10),
                        Text(homeCategoryLabel(context, category.code)),
                      ],
                    ),
                  ),
              ],
              onChanged: _isLinked
                  ? null
                  : (value) {
                      if (value != null) {
                        setState(() => _categoryCode = value);
                      }
                    },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _memberController,
              enabled: !_isLinked,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(
                labelText: context.tr(
                  'Member / person (optional)',
                  'সদস্য / ব্যক্তি (ঐচ্ছিক)',
                ),
                hintText: context.tr(
                  'Who received or spent it at home',
                  'বাড়িতে কে পেয়েছেন বা খরচ করেছেন',
                ),
                border: const OutlineInputBorder(),
              ),
            ),
            if (!_isLinked && pastMembers.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final member in pastMembers.take(8))
                    ActionChip(
                      label: Text(member),
                      onPressed: () =>
                          setState(() => _memberController.text = member),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.calendar_month_outlined),
              title: Text(context.tr('Date', 'তারিখ')),
              subtitle: Text(homeDateText(context, AppDates.toDb(_date))),
              trailing: _isLinked
                  ? const Icon(Icons.lock_outline)
                  : const Icon(Icons.edit_outlined),
              onTap: _isLinked ? null : _pickDate,
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: _noteController,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: _isSaving ? null : _save,
              icon: const Icon(Icons.save_outlined),
              label: Text(
                _isLinked
                    ? context.tr('Save note', 'নোট সেভ করুন')
                    : context.tr('Save entry', 'এন্ট্রি সেভ করুন'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
