import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/budget_repository.dart';
import '../../domain/budget.dart';
import '../../domain/budget_month.dart';
import '../../domain/transaction_type.dart';
import '../providers/budget_provider.dart';
import '../providers/category_provider.dart';

/// What the budget form needs: the month, and the budget when editing.
class BudgetFormArgs {
  const BudgetFormArgs({
    required this.month,
    this.budget,
    this.initialCategoryId,
  });

  final BudgetMonth month;
  final Budget? budget;

  /// Category picked in advance (the Food budget shortcut), add only.
  final int? initialCategoryId;
}

/// Add a budget (pick a category + amount) or edit the amount of one.
class BudgetFormScreen extends ConsumerStatefulWidget {
  const BudgetFormScreen({super.key, required this.args});

  final BudgetFormArgs args;

  @override
  ConsumerState<BudgetFormScreen> createState() => _BudgetFormScreenState();
}

class _BudgetFormScreenState extends ConsumerState<BudgetFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  int? _categoryId;
  bool _submitted = false;
  bool _isSaving = false;

  BudgetMonth get _month => widget.args.month;
  Budget? get _budget => widget.args.budget;
  bool get _isEditing => _budget != null;

  @override
  void initState() {
    super.initState();
    final budget = _budget;
    _categoryId = budget?.categoryId ?? widget.args.initialCategoryId;
    _amountController = TextEditingController(
      text: budget == null ? '' : Money.toPlainText(budget.amountMinor),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // Ignore a second tap while the first save is still running.
    if (_isSaving) return;
    setState(() => _submitted = true);
    final formOk = _formKey.currentState!.validate();
    if (!formOk || _categoryId == null) return;

    final amount = Money.parseToMinor(_amountController.text);
    if (amount == null || amount <= 0) return;

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(budgetRepositoryProvider);
      final budget = _budget;
      if (budget == null) {
        await repository.add(
          month: _month,
          categoryId: _categoryId!,
          amountMinor: amount,
        );
      } else {
        await repository.updateAmount(budget.id, amount);
      }
      ref.invalidate(budgetSummaryProvider);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      _showError(
        _messageFor(
          error,
          'save the budget',
          'বাজেটটি সেভ করা যায়নি। আবার চেষ্টা করুন।',
        ),
      );
    }
  }

  Future<void> _delete() async {
    final budget = _budget;
    if (budget == null || _isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Delete the ${budget.categoryName} budget?',
            '${budget.categoryName} বাজেটটি মুছবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'The ${_month.label} budget will be removed. '
                'Your transactions are not affected.',
            '${_monthLabel(dialogContext, _month)}-এর বাজেটটি মুছে যাবে। '
                'আপনার লেনদেনে কোনো প্রভাব পড়বে না।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Delete', 'মুছুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isSaving = true);
    try {
      await ref.read(budgetRepositoryProvider).delete(budget.id);
      ref.invalidate(budgetSummaryProvider);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      _showError(
        _messageFor(
          error,
          'delete the budget',
          'বাজেটটি মোছা যায়নি। আবার চেষ্টা করুন।',
        ),
      );
    }
  }

  /// Our own rule messages are shown as they are; anything else (for example
  /// a database problem) gets the friendly wording.
  String _messageFor(Object error, String action, String bangla) {
    return context.tr(
      error is InvalidBudgetException
          ? error.message
          : ErrorText.friendly(error, action: action),
      bangla,
    );
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _isSaving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categories = ref.watch(categoriesProvider);
    final summary = ref.watch(budgetSummaryProvider(_month));
    final budget = _budget;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit budget', 'বাজেট বদলান')
              : context.tr('Add budget', 'বাজেট যোগ করুন'),
        ),
        actions: [
          if (_isEditing)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: context.tr('Delete budget', 'বাজেট মুছুন'),
              onPressed: _isSaving ? null : _delete,
            ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                _monthLabel(context, _month),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Category', 'ক্যাটাগরি'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              if (budget != null) ...[
                Chip(label: Text(budget.categoryName)),
                if (budget.categoryArchived)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      context.tr(
                        'This category is archived. You can still change or '
                            'delete this budget.',
                        'এই ক্যাটাগরি আর্কাইভ করা। তবু এই বাজেট বদলাতে বা '
                            'মুছতে পারবেন।',
                      ),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ] else
                categories.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (error, _) => Text(
                    context.tr(
                      ErrorText.friendly(error, action: 'load categories'),
                      'ক্যাটাগরি লোড করা যায়নি। আবার চেষ্টা করুন।',
                    ),
                  ),
                  data: (list) {
                    final taken = {
                      for (final item
                          in summary.value?.budgets ?? const <Budget>[])
                        item.categoryId,
                    };
                    final choices = [
                      for (final category in list)
                        if (category.kind == TransactionType.expense &&
                            !taken.contains(category.id))
                          category,
                    ];
                    if (choices.isEmpty) {
                      return Text(
                        context.tr(
                          'Every expense category already has a budget for '
                              '${_month.label}.',
                          '${_monthLabel(context, _month)}-এর জন্য সব খরচের '
                              'ক্যাটাগরির বাজেট আগেই আছে।',
                        ),
                        style: theme.textTheme.bodyMedium,
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final category in choices)
                              ChoiceChip(
                                label: Text(category.name),
                                selected: _categoryId == category.id,
                                onSelected: _isSaving
                                    ? null
                                    : (_) => setState(
                                        () => _categoryId = category.id,
                                      ),
                              ),
                          ],
                        ),
                        if (_submitted && _categoryId == null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              context.tr(
                                'Choose a category',
                                'একটি ক্যাটাগরি বেছে নিন',
                              ),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.error,
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
              const SizedBox(height: 24),
              TextFormField(
                controller: _amountController,
                enabled: !_isSaving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: context.tr('Monthly budget', 'মাসিক বাজেট'),
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                ),
                validator: (value) =>
                    _trAmountError(context, Money.validateAmountText(value)),
                autovalidateMode: AutovalidateMode.onUserInteraction,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: _isSaving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        _isEditing
                            ? context.tr('Save changes', 'পরিবর্তন সেভ করুন')
                            : context.tr('Save budget', 'বাজেট সেভ করুন'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Month name in Bangla in Bangla mode (Western digits stay).
String _monthLabel(BuildContext context, BudgetMonth month) => context.tr(
  month.label,
  '${const ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর'][month.month - 1]} ${month.year}',
);

/// Bangla for the amount validator messages from Money (core).
String? _trAmountError(BuildContext context, String? message) => message == null
    ? null
    : context.tr(message, switch (message) {
        'Enter an amount' => 'টাকার পরিমাণ দিন',
        'The amount must be greater than zero' => 'পরিমাণ শূন্যের বেশি হতে হবে',
        _ => 'সঠিক পরিমাণ দিন, যেমন 1250.50',
      });
