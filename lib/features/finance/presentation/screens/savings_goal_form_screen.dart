import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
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
      helpText: 'Choose the deadline',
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
      setState(() => _dateError = 'Choose a deadline');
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
      final message = error is InvalidSavingsException
          ? error.message
          : ErrorText.friendly(error, action: 'save the goal');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(_isEditing ? 'Edit goal' : 'Add goal')),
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
                decoration: const InputDecoration(
                  labelText: 'Goal name',
                  hintText: 'For example: Emergency fund',
                  border: OutlineInputBorder(),
                ),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter a goal name' : null,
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
                  labelText: 'Target amount',
                  prefixText: '${AppConstants.defaultCurrency} ',
                  border: const OutlineInputBorder(),
                ),
                validator: Money.validateAmountText,
              ),
              const SizedBox(height: 16),
              Text('Deadline (required)', style: theme.textTheme.titleSmall),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _isSaving ? null : _pickDate,
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  _targetDate == null
                      ? 'Choose a deadline'
                      : AppDates.display(_targetDate!),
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
                decoration: const InputDecoration(
                  labelText: 'Note (optional)',
                  border: OutlineInputBorder(),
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
                    : Text(_isEditing ? 'Save changes' : 'Save goal'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
