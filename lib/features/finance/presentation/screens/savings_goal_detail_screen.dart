import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/savings_repository.dart';
import '../../domain/savings_goal.dart';
import '../providers/savings_provider.dart';
import 'savings_allocation_form_screen.dart';

/// One goal: progress, where its money is, and the history.
class SavingsGoalDetailScreen extends ConsumerStatefulWidget {
  const SavingsGoalDetailScreen({super.key, required this.goalId});

  final int goalId;

  @override
  ConsumerState<SavingsGoalDetailScreen> createState() =>
      _SavingsGoalDetailScreenState();
}

class _SavingsGoalDetailScreenState
    extends ConsumerState<SavingsGoalDetailScreen> {
  bool _isBusy = false;

  Future<void> _archive(GoalDetail detail) async {
    if (_isBusy) return;
    final goal = detail.goal;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Archive "${goal.name}"?',
            '"${goal.name}" আর্কাইভ করবেন?',
          ),
        ),
        content: Text(
          goal.savedMinor > 0
              ? dialogContext.tr(
                  'The ${Money.format(goal.savedMinor)} set aside for this goal '
                      'will be released back to your accounts, and the goal will '
                      'be hidden. Its history is kept.',
                  'এই লক্ষ্যের জন্য আলাদা রাখা ${Money.format(goal.savedMinor)} '
                      'আপনার অ্যাকাউন্টে ফিরে যাবে, আর লক্ষ্যটি লুকানো থাকবে। '
                      'এর ইতিহাস রাখা হবে।',
                )
              : dialogContext.tr(
                  'The goal will be hidden. Its history is kept.',
                  'লক্ষ্যটি লুকানো থাকবে। এর ইতিহাস রাখা হবে।',
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              goal.savedMinor > 0
                  ? dialogContext.tr(
                      'Release and archive',
                      'ফিরিয়ে আর্কাইভ করুন',
                    )
                  : dialogContext.tr('Archive', 'আর্কাইভ করুন'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _isBusy = true);
    try {
      await ref.read(savingsRepositoryProvider).archiveGoal(goal.id);
      invalidateSavingsData(ref);
      if (mounted) context.pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _isBusy = false);
      final message = context.tr(
        error is InvalidSavingsException
            ? error.message
            : ErrorText.friendly(error, action: 'archive the goal'),
        'লক্ষ্যটি আর্কাইভ করা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(savingsGoalDetailProvider(widget.goalId));

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Savings goal', 'সঞ্চয়ের লক্ষ্য')),
        actions: [
          if (detail.value != null) ...[
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: context.tr('Edit goal', 'লক্ষ্য বদলান'),
              onPressed: _isBusy
                  ? null
                  : () => context.push(
                      AppRoutes.savingsGoalForm,
                      extra: detail.value!.goal,
                    ),
            ),
            IconButton(
              icon: const Icon(Icons.archive_outlined),
              tooltip: context.tr('Archive goal', 'লক্ষ্য আর্কাইভ করুন'),
              onPressed: _isBusy ? null : () => _archive(detail.value!),
            ),
          ],
        ],
      ),
      body: detail.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 48,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr(
                    error is InvalidSavingsException
                        ? error.message
                        : ErrorText.friendly(error, action: 'load this goal'),
                    'এই লক্ষ্য লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                OutlinedButton(
                  onPressed: () =>
                      ref.invalidate(savingsGoalDetailProvider(widget.goalId)),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (data) => _Body(detail: data),
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.detail});

  final GoalDetail detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final goal = detail.goal;
    final today = AppDates.today();
    final deadline = _deadlineLabel(context, goal, today);
    final barColor = goal.isCompleted
        ? colors.income
        : theme.colorScheme.primary;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: theme.colorScheme.primaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  goal.name,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                if (goal.note != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    goal.note!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Money.format(goal.savedMinor),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
                Text(
                  context.tr(
                    'of ${Money.format(goal.targetMinor)} · ${goal.percent}%',
                    '${Money.format(goal.targetMinor)}-এর মধ্যে · ${goal.percent}%',
                  ),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: goal.progress,
                    minHeight: 10,
                    color: barColor,
                    backgroundColor: barColor.withValues(alpha: 0.2),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        goal.isCompleted
                            ? context.tr('Goal reached', 'লক্ষ্য পূরণ হয়েছে')
                            : context.tr(
                                '${Money.format(goal.remainingMinor)} to go',
                                'আর ${Money.format(goal.remainingMinor)} বাকি',
                              ),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: goal.isCompleted
                              ? colors.income
                              : theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    if (goal.targetDate != null)
                      Flexible(
                        child: Text(
                          deadline == null
                              ? context.tr(
                                  'Target ${AppDates.display(AppDates.fromDb(goal.targetDate!))}',
                                  'লক্ষ্য ${_dateLabel(context, AppDates.fromDb(goal.targetDate!))}',
                                )
                              : '$deadline · ${_dateLabel(context, AppDates.fromDb(goal.targetDate!))}',
                          textAlign: TextAlign.end,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: goal.isOverdue(today)
                                ? colors.upcoming
                                : theme.colorScheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => context.push(
                  AppRoutes.savingsAllocationForm,
                  extra: AllocationFormArgs(goal: goal, isRelease: false),
                ),
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add money', 'টাকা যোগ করুন')),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: detail.byAccount.isEmpty
                    ? null
                    : () => context.push(
                        AppRoutes.savingsAllocationForm,
                        extra: AllocationFormArgs(
                          goal: goal,
                          isRelease: true,
                          savedByAccount: detail.byAccount,
                        ),
                      ),
                icon: const Icon(Icons.remove),
                label: Text(context.tr('Take out', 'তুলে নিন')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Text(
          context.tr('Where the money is', 'টাকা কোথায় আছে'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (detail.byAccount.isEmpty)
          Text(
            context.tr('Nothing set aside yet.', 'এখনো কিছু আলাদা রাখা হয়নি।'),
            style: theme.textTheme.bodyMedium,
          )
        else
          for (final item in detail.byAccount)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(
                item.accountName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                Money.format(item.savedMinor),
                style: theme.textTheme.titleSmall,
              ),
            ),
        const SizedBox(height: 24),
        Text(
          context.tr('History', 'ইতিহাস'),
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        if (detail.allocations.isEmpty)
          Text(
            context.tr('No records yet.', 'এখনো রেকর্ড নেই।'),
            style: theme.textTheme.bodyMedium,
          )
        else
          for (final item in detail.allocations)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(
                backgroundColor:
                    (item.isRelease ? colors.transfer : colors.income)
                        .withValues(alpha: 0.14),
                foregroundColor: item.isRelease
                    ? colors.transfer
                    : colors.income,
                child: Icon(item.isRelease ? Icons.remove : Icons.add),
              ),
              title: Text(
                item.isRelease
                    ? context.tr(
                        'Taken out · ${item.accountName}',
                        'তুলে নেওয়া · ${item.accountName}',
                      )
                    : context.tr(
                        'Set aside · ${item.accountName}',
                        'আলাদা রাখা · ${item.accountName}',
                      ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                item.note == null
                    ? _dateLabel(context, AppDates.fromDb(item.occurredOn))
                    : '${_dateLabel(context, AppDates.fromDb(item.occurredOn))} · ${item.note}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: Text(
                '${item.isRelease ? '-' : '+'}${Money.format(item.absoluteMinor)}',
                style: theme.textTheme.titleSmall?.copyWith(
                  color: item.isRelease ? colors.transfer : colors.income,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
      ],
    );
  }
}

/// Date with a Bangla month name in Bangla mode (Western digits stay).
String _dateLabel(BuildContext context, DateTime date) => context.tr(
  AppDates.display(date),
  '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
);

String? _deadlineLabel(BuildContext context, SavingsGoal goal, String today) {
  final english = goal.deadlineLabel(today);
  if (english == null) return null;
  final days = goal.daysLeft(today)!;
  return context.tr(english, switch (days) {
    > 1 => '$days দিন বাকি',
    1 => '1 দিন বাকি',
    0 => 'আজ শেষ তারিখ',
    -1 => '1 দিন পেরিয়ে গেছে',
    _ => '${-days} দিন পেরিয়ে গেছে',
  });
}
