import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_text.dart';
import '../../../../core/i18n/language_scope.dart';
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
          dialogContext.tr(
            'This permanently deletes $subject.',
            'এতে $subject স্থায়ীভাবে মুছে যাবে।',
          ),
          if (dialogContext.isBangla)
            ..._impactLinesBn(impact)
          else
            ...impact.lines,
          ?extraNote,
          dialogContext.tr(
            'This cannot be undone. If you may need this data later, '
                'export a backup first (Settings > Backup).',
            'এটা আর ফেরানো যাবে না। পরে এই তথ্য লাগতে পারে মনে হলে '
                'আগে ব্যাকআপ নিন (সেটিংস > ব্যাকআপ)।',
          ),
        ].join('\n\n'),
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
  return confirmed ?? false;
}

void _snack(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

String _message(
  BuildContext context,
  Object error,
  String action,
  String bangla,
) {
  final String english;
  if (error is InvalidCategoryException) {
    english = error.message;
  } else if (error is InvalidSavingsException) {
    english = error.message;
  } else {
    english = ErrorText.friendly(error, action: action);
  }
  return context.tr(english, bangla);
}

/// Bangla version of [DeleteImpact.lines] (the domain builds English).
List<String> _impactLinesBn(DeleteImpact impact) {
  final parts = <String>[
    if (impact.transactions > 0) '${impact.transactions}টি লেনদেন',
    if (impact.budgets > 0) '${impact.budgets}টি বাজেট',
    if (impact.allocations > 0) '${impact.allocations}টি সঞ্চয়ের রেকর্ড',
    if (impact.remittances > 0) '${impact.remittances}টি রেমিট্যান্স',
    if (impact.workReceipts > 0) '${impact.workReceipts}টি কাজের পেমেন্ট',
    if (impact.recurringRules > 0) '${impact.recurringRules}টি রিকারিং নিয়ম',
    if (impact.loans > 0) '${impact.loans}টি দেনা-পাওনা',
    if (impact.loanPayments > 0) '${impact.loanPayments}টি দেনা-পাওনার কিস্তি',
    if (impact.cashReconciliations > 0)
      '${impact.cashReconciliations}টি ক্যাশ মিলানো রেকর্ড',
    if (impact.bills > 0) '${impact.bills}টি বিল',
    if (impact.billPayments > 0) '${impact.billPayments}টি বিলের পেমেন্ট',
    if (impact.salarySlips > 0) '${impact.salarySlips}টি বেতনের স্লিপ',
    if (impact.salaryDeductions > 0) '${impact.salaryDeductions}টি বেতন কাটা',
    if (impact.homeEntries > 0) '${impact.homeEntries}টি বাড়ির হিসাব',
  ];
  if (parts.isEmpty) return const [];
  return ['এর সঙ্গে ${parts.join(', ')}-ও মুছে যাবে।'];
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
    _snack(
      context,
      _message(
        context,
        error,
        'check this account',
        'অ্যাকাউন্টটি যাচাই করা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: context.tr('Delete "${account.name}"?', '"${account.name}" মুছবেন?'),
    subject: context.tr(
      'the account "${account.name}"',
      '"${account.name}" অ্যাকাউন্টটি',
    ),
    impact: impact,
    extraNote: impact.transactions > 0
        ? context.tr(
            'Transfers to or from other accounts are deleted too, so '
                'those balances will change.',
            'অন্য অ্যাকাউন্টের সঙ্গে ট্রান্সফারগুলোও মুছে যাবে, তাই '
                'সেসব ব্যালেন্স বদলে যাবে।',
          )
        : null,
  );
  if (!confirmed) return false;
  try {
    await repository.delete(account.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(
      context,
      context.tr(
        'Account "${account.name}" deleted',
        '"${account.name}" অ্যাকাউন্ট মুছে গেছে',
      ),
    );
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(
      context,
      _message(
        context,
        error,
        'delete the account',
        'অ্যাকাউন্টটি মোছা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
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
    _snack(
      context,
      _message(
        context,
        error,
        'check this category',
        'ক্যাটাগরিটি যাচাই করা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: context.tr(
      'Delete "${category.name}"?',
      '"${category.name}" মুছবেন?',
    ),
    subject: context.tr(
      'the ${category.kind.label.toLowerCase()} '
          'category "${category.name}"',
      '${category.kind.code == 'income' ? 'আয়ের' : 'খরচের'} '
          '"${category.name}" ক্যাটাগরিটি',
    ),
    impact: impact,
    extraNote: impact.transactions > 0
        ? context.tr(
            'Deleting those transactions changes account balances and '
                'reports.',
            'সেসব লেনদেন মুছলে অ্যাকাউন্টের ব্যালেন্স ও রিপোর্ট বদলে যাবে।',
          )
        : null,
  );
  if (!confirmed) return false;
  try {
    await repository.deleteCategory(category.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(
      context,
      context.tr(
        'Category "${category.name}" deleted',
        '"${category.name}" ক্যাটাগরি মুছে গেছে',
      ),
    );
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(
      context,
      _message(
        context,
        error,
        'delete the category',
        'ক্যাটাগরিটি মোছা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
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
    _snack(
      context,
      _message(
        context,
        error,
        'check this goal',
        'লক্ষ্যটি যাচাই করা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
    return false;
  }
  if (!context.mounted) return false;
  final confirmed = await showDeleteConfirmation(
    context,
    title: context.tr('Delete "${goal.name}"?', '"${goal.name}" মুছবেন?'),
    subject: context.tr(
      'the savings goal "${goal.name}"',
      '"${goal.name}" সঞ্চয়ের লক্ষ্যটি',
    ),
    impact: impact,
    extraNote: context.tr(
      'Account balances do not change; money set aside for '
          'this goal is simply no longer reserved.',
      'অ্যাকাউন্টের ব্যালেন্স বদলাবে না; এই লক্ষ্যের জন্য আলাদা রাখা '
          'টাকা শুধু আর আলাদা থাকবে না।',
    ),
  );
  if (!confirmed) return false;
  try {
    await repository.deleteGoal(goal.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(
      context,
      context.tr(
        'Goal "${goal.name}" deleted',
        '"${goal.name}" লক্ষ্য মুছে গেছে',
      ),
    );
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(
      context,
      _message(
        context,
        error,
        'delete the goal',
        'লক্ষ্যটি মোছা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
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
  final what = allocation.isRelease
      ? context.tr('taken out', 'তুলে নেওয়া')
      : context.tr('set aside', 'আলাদা রাখা');
  final confirmed = await showDeleteConfirmation(
    context,
    title: context.tr('Delete this record?', 'এই রেকর্ডটি মুছবেন?'),
    subject: context.tr(
      'the ${Money.format(allocation.absoluteMinor)} $what '
          'record in ${allocation.accountName}',
      '${allocation.accountName} অ্যাকাউন্টে '
          '${Money.format(allocation.absoluteMinor)} $what রেকর্ডটি',
    ),
    impact: const DeleteImpact(),
    extraNote: context.tr(
      'The goal\'s saved amount and the account\'s set-aside '
          'amount will be recalculated without it.',
      'এটা ছাড়াই লক্ষ্যের জমানো টাকা ও অ্যাকাউন্টের আলাদা রাখা টাকা '
          'আবার হিসাব করা হবে।',
    ),
  );
  if (!confirmed) return false;
  try {
    await ref.read(savingsRepositoryProvider).deleteAllocation(allocation.id);
    refreshAllFinanceData(ref);
    if (!context.mounted) return false;
    _snack(context, context.tr('Record deleted', 'রেকর্ড মুছে গেছে'));
    return true;
  } catch (error) {
    if (!context.mounted) return false;
    _snack(
      context,
      _message(
        context,
        error,
        'delete the record',
        'রেকর্ডটি মোছা যায়নি। আবার চেষ্টা করুন।',
      ),
    );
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
          Expanded(
            child: Text(
              context.tr(
                'Could not load $label.',
                '${switch (label) {
                  'archived accounts' => 'আর্কাইভ করা অ্যাকাউন্ট',
                  'archived categories' => 'আর্কাইভ করা ক্যাটাগরি',
                  'archived goals' => 'আর্কাইভ করা লক্ষ্য',
                  _ => label,
                }} লোড করা যায়নি।',
              ),
            ),
          ),
          TextButton(
            onPressed: onRetry,
            child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
          ),
        ],
      ),
    );
  }
}
