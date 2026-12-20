import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/category_repository.dart';
import '../../data/savings_repository.dart';
import '../../domain/account.dart';
import '../../domain/category.dart';
import '../../domain/delete_impact.dart';
import '../../domain/savings_goal.dart';
import '../providers/account_provider.dart';
import '../providers/category_provider.dart';
import '../providers/finance_refresh.dart';
import '../providers/savings_provider.dart';

/// Shared delete flows for Finance (owner decision, 2026-12-20): delete
/// is allowed everywhere, including real data, but only after a
/// confirmation that shows how much linked data will also be deleted,
/// warns it is permanent, and suggests a backup first.

/// The confirmation dialog itself. Returns true only on "Delete".
Future<bool> showDeleteConfirmation(
  BuildContext context, {
  required String title,
  required String subject,
  required DeleteImpact impact,
  String? extraNote,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(
        [
          'This permanently deletes $subject.',
          ...impact.lines,
          ?extraNote,
          'This cannot be undone. If you may need this data later, '
              'export a backup first (Settings > Backup).',
        ].join('\n\n'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

void _snack(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _message(Object error, String action) {
  if (error is InvalidCategoryException) return error.message;
  if (error is InvalidSavingsException) return error.message;
  return ErrorText.friendly(error, action: action);
}

/// Confirms and deletes an account with its transactions and savings
/// records. Returns true when the account was deleted.
Future<bool> confirmAndDeleteAccount(
  BuildContext context,
  WidgetRef ref,
  Account account,
) async {
  final repository = ref.read(accountRepositoryProvider);
  final DeleteImpact impact;
  try {
    impact = await repository.deleteImpact(account.id);
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'check this account'));
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: 'Delete "${account.name}"?',
    subject: 'the account "${account.name}"',
    impact: impact,
    extraNote: impact.transactions > 0
        ? 'Transfers to or from other accounts are deleted too, so '
              'those balances will change.'
        : null,
  );
  if (!confirmed) return false;
  try {
    await repository.delete(account.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(context, 'Account "${account.name}" deleted');
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'delete the account'));
    return false;
  }
}

/// Confirms and deletes a category with its transactions and budgets.
/// Returns true when the category was deleted.
Future<bool> confirmAndDeleteCategory(
  BuildContext context,
  WidgetRef ref,
  Category category,
) async {
  final repository = ref.read(categoryRepositoryProvider);
  final DeleteImpact impact;
  try {
    impact = await repository.deleteImpact(category.id);
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'check this category'));
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: 'Delete "${category.name}"?',
    subject:
        'the ${category.kind.label.toLowerCase()} '
        'category "${category.name}"',
    impact: impact,
    extraNote: impact.transactions > 0
        ? 'Deleting those transactions changes account balances and '
              'reports.'
        : null,
  );
  if (!confirmed) return false;
  try {
    await repository.deleteCategory(category.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(context, 'Category "${category.name}" deleted');
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'delete the category'));
    return false;
  }
}

/// Confirms and deletes a savings goal with its allocation records.
/// Returns true when the goal was deleted.
Future<bool> confirmAndDeleteGoal(
  BuildContext context,
  WidgetRef ref,
  SavingsGoal goal,
) async {
  final repository = ref.read(savingsRepositoryProvider);
  final DeleteImpact impact;
  try {
    impact = await repository.deleteImpact(goal.id);
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'check this goal'));
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: 'Delete "${goal.name}"?',
    subject: 'the savings goal "${goal.name}"',
    impact: impact,
    extraNote:
        'Account balances do not change; money set aside for '
        'this goal is simply no longer reserved.',
  );
  if (!confirmed) return false;
  try {
    await repository.deleteGoal(goal.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(context, 'Goal "${goal.name}" deleted');
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'delete the goal'));
    return false;
  }
}

/// Confirms and deletes ONE allocation record from a goal's history.
/// Returns true when the record was deleted.
Future<bool> confirmAndDeleteAllocation(
  BuildContext context,
  WidgetRef ref,
  SavingsAllocation allocation,
) async {
  final what = allocation.isRelease ? 'taken out' : 'set aside';
  final confirmed = await showDeleteConfirmation(
    context,
    title: 'Delete this record?',
    subject:
        'the ${Money.format(allocation.absoluteMinor)} $what '
        'record in ${allocation.accountName}',
    impact: const DeleteImpact(),
    extraNote:
        'The goal\'s saved amount and the account\'s set-aside '
        'amount will be recalculated without it.',
  );
  if (!confirmed) return false;
  try {
    await ref.read(savingsRepositoryProvider).deleteAllocation(allocation.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(context, 'Record deleted');
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(context, _message(error, 'delete the record'));
    return false;
  }
}

/// Shown when an archived-items list fails to load, so archived data
/// never silently vanishes (the sections exist to prevent exactly
/// that). Tap Try again to reload.
class ArchivedErrorRow extends StatelessWidget {
  const ArchivedErrorRow({
    super.key,
    required this.label,
    required this.onRetry,
  });

  final String label;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
      child: Row(
        children: [
          Icon(Icons.error_outline, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(child: Text('Could not load $label.')),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
