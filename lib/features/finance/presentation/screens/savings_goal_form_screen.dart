import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/savings_repository.dart';
import '../../domain/savings_goal.dart';
import '../providers/savings_provider.dart';

/// Add a savings goal, or edit one (name, target, date, note).
class SavingsGoalFormScreen extends ConsumerStatefulWidget {
  const SavingsGoalFormScreen({super.key, this.goal});

  final SavingsGoal? goal;

  @override
  ConsumerState<SavingsGoalFormScreen> createState() =>
      _SavingsGoalFormScreenState();
}

class _SavingsGoalFormScreenState extends ConsumerState<SavingsGoalFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _targetController;
  late final TextEditingController _noteController;
  DateTime? _targetDate;
  String? _dateError;
  bool _isSaving = false;

  bool get _isEditing => widget.goal != null;

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    _nameController = TextEditingController(text: goal?.name ?? '');
    _targetController = TextEditingController(
      text: goal == null ? '' : Money.toPlainText(goal.targetMinor),
    );
    _noteController = TextEditingController(text: goal?.note ?? '');
    final date = goal?.targetDate;
    _targetDate = date == null ? null : AppDates.fromDb(date);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    // The deadline cannot be before today. An overdue goal being edited
    // starts the picker on today (its old past date can be kept by not
    // touching the date button).
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final current = _targetDate;
    final initial = (current == null || current.isBefore(today))
        ? today
        : current;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: today,
      lastDate: DateTime(2100, 12, 31),
      helpText: context.tr('Choose the deadline', 'শেষ তারিখ বেছে নিন'),
    );
    if (picked != null) {
      setState(() {
        _targetDate = picked;
        _dateError = null;
      });
    }
  }

  Future<void> _save() async {
    // Ignore a second tap while the first save is still running.
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    final target = Money.parseToMinor(_targetController.text);
    if (target == null || target <= 0) return;
    final deadline = _targetDate;
    if (deadline == null) {
      setState(
        () => _dateError = context.tr(
          'Choose a deadline',
          'একটি শেষ তারিখ বেছে নিন',
        ),
      );
      return;
    }

    FocusScope.of(context).unfocus();
    setState(() => _isSaving = true);
    try {
      final repository = ref.read(savingsRepositoryProvider);
      final date = AppDates.toDb(deadline);
      final goal = widget.goal;
      if (goal == null) {
        await repository.addGoal(
          name: _nameController.text,
          targetMinor: target,
          targetDate: date,
          note: _noteController.text,
        );
      } else {
        await repository.updateGoal(
          id: goal.id,
          name: _nameController.text,
          targetMinor: target,
          targetDate: date,
          note: _noteController.text,
        );
      }
      invalidateSavingsData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      final message = context.tr(
        error is InvalidSavingsException
            ? error.message
            : ErrorText.friendly(error, action: 'save the goal'),
        'লক্ষ্যটি সেভ করা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEditing
              ? context.tr('Edit goal', 'লক্ষ্য বদলান')
              : context.tr('Add goal', 'লক্ষ্য যোগ করুন'),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_isSaving,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 60,
                decoration: InputDecoration(
                  labelText: context.tr('Goal name', 'লক্ষ্যের নাম'),
                  hintText: context.tr(
                    'For example: Emergency fund',
                    'যেমন: জরুরি তহবিল',
                  ),
                  border: const OutlineInputBorder(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? context.tr('Enter a goal name', 'লক্ষ্যের নাম দিন')
                    : null,
              ),
              const SizedBox(height: 8),
              TextFormField(
                controller: _targetController,
                enabled: !_isSaving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: context.tr('Target amount', 'লক্ষ্যের পরিমাণ'),
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                ),
                validator: (value) =>
                    _trAmountError(context, Money.validateAmountText(value)),
              ),
              const SizedBox(height: 16),
              Text(
                context.tr('Deadline (required)', 'শেষ তারিখ (অবশ্যই লাগবে)'),
                style: theme.textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _targetDate == null
                      ? context.tr('Choose a deadline', 'শেষ তারিখ বেছে নিন')
                      : _dateLabel(context, _targetDate!),
                ),
              ),
              if (_dateError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6, left: 12),
                  child: Text(
                    _dateError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _noteController,
                enabled: !_isSaving,
                maxLength: 200,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: context.tr('Note (optional)', 'নোট (ঐচ্ছিক)'),
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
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
                            : context.tr('Save goal', 'লক্ষ্য সেভ করুন'),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Date with a Bangla month name in Bangla mode (Western digits stay).
String _dateLabel(BuildContext context, DateTime date) => context.tr(
  AppDates.display(date),
  '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
);

/// Bangla for the amount validator messages from Money (core).
String? _trAmountError(BuildContext context, String? message) => message == null
    ? null
    : context.tr(message, switch (message) {
        'Enter an amount' => 'টাকার পরিমাণ দিন',
        'The amount must be greater than zero' => 'পরিমাণ শূন্যের বেশি হতে হবে',
        _ => 'সঠিক পরিমাণ দিন, যেমন 1250.50',
      });
