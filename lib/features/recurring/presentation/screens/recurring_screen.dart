import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../../finance/domain/budget.dart';
import '../../../finance/domain/budget_month.dart';
import '../../../finance/domain/transaction_type.dart';
import '../../../finance/presentation/providers/budget_provider.dart';
import '../../../finance/presentation/providers/category_provider.dart';
import '../../../finance/presentation/screens/budget_form_screen.dart';
import '../../domain/recurring.dart';
import '../providers/recurring_provider.dart';
import '../widgets/confirm_occurrence_sheet.dart';

/// Recurring income/expense, ASK FIRST: pending confirmations at the
/// top ("Salary expected this month — received?", "Room rent due in
/// 3 days"), then the monthly Food budget, then the rules. Nothing
/// posts without his tap on Confirm.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(recurringOverviewProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Recurring', 'নিয়মিত'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await context.push(AppRoutes.recurringRuleForm);
          ref.invalidate(recurringOverviewProvider);
        },
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add recurring', 'নিয়মিত যোগ করুন')),
      ),
      body: overview.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorBody(
          message: ErrorText.friendly(error, action: 'load recurring'),
          onRetry: () => ref.invalidate(recurringOverviewProvider),
        ),
        data: (data) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(recurringOverviewProvider);
            ref.invalidate(budgetSummaryProvider);
            await ref.read(recurringOverviewProvider.future);
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (data.attention.isNotEmpty) ...[
                        _SectionTitle(
                          context.tr(
                            'Waiting for you (${data.attention.length})',
                            'আপনার জন্য অপেক্ষা করছে (${data.attention.length})',
                          ),
                        ),
                        for (final item in data.attention)
                          _PendingCard(item: item, today: data.today),
                        const SizedBox(height: 8),
                      ],
                      if (data.snoozed.isNotEmpty) ...[
                        _SectionTitle(
                          context.tr('Remind me later', 'পরে মনে করিয়ে দিন'),
                        ),
                        for (final item in data.snoozed)
                          _PendingCard(item: item, today: data.today),
                        const SizedBox(height: 8),
                      ],
                      const _FoodBudgetCard(),
                      const SizedBox(height: 16),
                      _SectionTitle(context.tr('Monthly rules', 'মাসিক নিয়ম')),
                      if (data.rules.isEmpty)
                        const _EmptyRules()
                      else
                        for (final rule in data.rules)
                          _RuleTile(
                            rule: rule,
                            current: data.currentByRuleId[rule.id],
                            today: data.today,
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _ErrorBody extends StatelessWidget {
  const _ErrorBody({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyRules extends StatelessWidget {
  const _EmptyRules();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr(
                'No recurring rules yet',
                'এখনো কোনো নিয়মিত নিয়ম নেই',
              ),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.tr(
                'Add Salary (amount and day vary — the app asks each '
                    'month and you enter the real amount when it arrives) '
                    'or Room rent (fixed day, reminded before). Nothing '
                    'ever posts by itself; the app asks first.',
                'বেতন যোগ করুন (টাকার পরিমাণ আর দিন বদলায় — অ্যাপ প্রতি '
                    'মাসে জিজ্ঞেস করবে, টাকা এলে আসল পরিমাণটা আপনি লিখবেন) '
                    'অথবা রুম ভাড়া (নির্দিষ্ট দিন, আগে মনে করিয়ে দেবে)। '
                    'কিছুই নিজে থেকে পোস্ট হয় না; অ্যাপ আগে জিজ্ঞেস করে।',
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => context.push(AppRoutes.recurringRuleForm),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add recurring', 'নিয়মিত যোগ করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

/// One pending month: the question, Confirm / Skip / Remind later.
class _PendingCard extends ConsumerStatefulWidget {
  const _PendingCard({required this.item, required this.today});

  final RecurringItem item;
  final String today;

  @override
  ConsumerState<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends ConsumerState<_PendingCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      refreshRecurringData(ref);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(ErrorText.friendly(error, action: 'update this')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = widget.item;
    final overdue = RecurringMath.isOverdue(item, widget.today);
    final snoozedUntil = item.occurrence.snoozedUntil;
    final isSnoozed =
        snoozedUntil != null && snoozedUntil.compareTo(widget.today) > 0;
    return Card(
      color: overdue && !isSnoozed
          ? theme.colorScheme.errorContainer
          : theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  item.rule.kind == TransactionType.income
                      ? Icons.arrow_downward
                      : Icons.arrow_upward,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    RecurringMath.confirmQuestion(
                      item,
                      widget.today,
                      bangla: context.isBangla,
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                RecurringMath.pendingLabel(
                  item,
                  widget.today,
                  bangla: context.isBangla,
                ),
                if (item.rule.amountMinor != null)
                  context.tr(
                    'Expected ${Money.format(item.rule.amountMinor!)}',
                    'প্রত্যাশিত ${Money.format(item.rule.amountMinor!)}',
                  ),
                if (item.rule.amountVaries)
                  context.tr('Amount varies', 'টাকার পরিমাণ বদলায়'),
                if (isSnoozed)
                  context.tr(
                    'Reminding again '
                        '${AppDates.display(AppDates.fromDb(snoozedUntil))}',
                    'আবার মনে করিয়ে দেবে '
                        '${AppDates.display(AppDates.fromDb(snoozedUntil))}',
                  ),
              ].join(' · '),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => showConfirmOccurrenceSheet(
                          context,
                          ref,
                          item: item,
                        ),
                  child: Text(
                    item.rule.kind == TransactionType.income
                        ? context.tr('Yes, received', 'হ্যাঁ, পেয়েছি')
                        : context.tr('Yes, paid', 'হ্যাঁ, দিয়েছি'),
                  ),
                ),
                OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => ref
                              .read(recurringRepositoryProvider)
                              .snooze(item.occurrence.id),
                          context.tr(
                            'OK, reminding in 3 days.',
                            'ঠিক আছে, 3 দিন পরে মনে করিয়ে দেব।',
                          ),
                        ),
                  child: Text(context.tr('Remind later', 'পরে মনে করিয়ে দিন')),
                ),
                TextButton(
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => ref
                              .read(recurringRepositoryProvider)
                              .skip(item.occurrence.id),
                          context.tr(
                            '${item.rule.title} skipped for '
                                '${RecurringMath.monthLabel(item.occurrence.period, bangla: context.isBangla)}.',
                            '${RecurringMath.monthLabel(item.occurrence.period, bangla: context.isBangla)}-এর জন্য '
                                '${item.rule.title} বাদ দেওয়া হয়েছে।',
                          ),
                        ),
                  child: Text(context.tr('Skip this month', 'এই মাস বাদ দিন')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Monthly Food budget: daily market shopping adds up against it.
/// Budgets are per month in this app (with "copy last month"), so
/// this card surfaces the current month, offers a one-tap repeat of
/// last month's Food budget, and shows last month's final total.
class _FoodBudgetCard extends ConsumerStatefulWidget {
  const _FoodBudgetCard();

  @override
  ConsumerState<_FoodBudgetCard> createState() => _FoodBudgetCardState();
}

class _FoodBudgetCardState extends ConsumerState<_FoodBudgetCard> {
  bool _busy = false;

  Future<void> _repeatLastMonth(Budget lastFood, BudgetMonth month) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref
          .read(budgetRepositoryProvider)
          .add(
            month: month,
            categoryId: lastFood.categoryId,
            amountMinor: lastFood.amountMinor,
          );
      ref.invalidate(budgetSummaryProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.tr(
                'Food budget for ${month.label} set to '
                    '${Money.format(lastFood.amountMinor)}.',
                '${month.label}-এর খাবারের বাজেট '
                    '${Money.format(lastFood.amountMinor)} করা হয়েছে।',
              ),
            ),
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              ErrorText.friendly(error, action: 'repeat the Food budget'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = BudgetMonth.fromDate(DateTime.now());
    final current = ref.watch(budgetSummaryProvider(month));
    final previousMonth = month.previous;
    final previous = previousMonth == null
        ? null
        : ref.watch(budgetSummaryProvider(previousMonth));
    final categories = ref.watch(categoriesProvider);

    final food = current.value == null
        ? null
        : RecurringMath.foodBudget(current.value!.budgets);
    final lastFood = previous?.value == null
        ? null
        : RecurringMath.foodBudget(previous!.value!.budgets);

    int? foodCategoryId;
    for (final category in categories.value ?? const []) {
      if (category.kind == TransactionType.expense &&
          category.name.trim().toLowerCase() == 'food') {
        foodCategoryId = category.id;
      }
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.restaurant_outlined),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.tr(
                      'Food budget · ${month.label}',
                      'খাবারের বাজেট · ${month.label}',
                    ),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push(AppRoutes.budgets),
                  child: Text(context.tr('Budgets', 'বাজেট')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (current.isLoading)
              const LinearProgressIndicator()
            else if (food != null) ...[
              Text(
                RecurringMath.foodBudgetLabel(food, bangla: context.isBangla),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: food.progress,
                color: food.isOver ? theme.colorScheme.error : null,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
              ),
              const SizedBox(height: 6),
              Text(
                context.tr(
                  'Daily market shopping adds up here. '
                      '${food.percentUsed}% of the month budget used.',
                  'প্রতিদিনের বাজারের খরচ এখানে যোগ হয়। '
                      'মাসের বাজেটের ${food.percentUsed}% খরচ হয়ে গেছে।',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ] else ...[
              Text(
                context.tr(
                  'No Food budget for this month yet. Set one and your '
                      'daily market shopping will add up against it, with '
                      'the month total at the end.',
                  'এই মাসের খাবারের বাজেট এখনো নেই। একটা ঠিক করুন, '
                      'তাহলে প্রতিদিনের বাজারের খরচ এর বিপরীতে যোগ হবে, '
                      'মাস শেষে মোট খরচসহ।',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (lastFood != null)
                    FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _repeatLastMonth(lastFood, month),
                      child: Text(
                        context.tr(
                          'Repeat last month '
                              '(${Money.format(lastFood.amountMinor)})',
                          'গত মাসেরটাই আবার '
                              '(${Money.format(lastFood.amountMinor)})',
                        ),
                      ),
                    ),
                  OutlinedButton(
                    onPressed: () => context.push(
                      AppRoutes.budgetForm,
                      extra: BudgetFormArgs(
                        month: month,
                        initialCategoryId: foodCategoryId,
                      ),
                    ),
                    child: Text(
                      context.tr('Set Food budget', 'খাবারের বাজেট ঠিক করুন'),
                    ),
                  ),
                ],
              ),
            ],
            if (lastFood != null && previousMonth != null) ...[
              const SizedBox(height: 10),
              Text(
                context.tr(
                  'Last month (${previousMonth.label}): spent '
                      '${Money.format(lastFood.spentMinor)} of '
                      '${Money.format(lastFood.amountMinor)}'
                      '${lastFood.isOver ? ' · over by ${Money.format(lastFood.overMinor)}' : ''}.',
                  'গত মাস (${previousMonth.label}): '
                      '${Money.format(lastFood.amountMinor)}-এর মধ্যে খরচ '
                      '${Money.format(lastFood.spentMinor)}'
                      '${lastFood.isOver ? ' · ${Money.format(lastFood.overMinor)} বেশি' : ''}।',
                ),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RuleTile extends ConsumerWidget {
  const _RuleTile({
    required this.rule,
    required this.current,
    required this.today,
  });

  final RecurringRule rule;
  final RecurringOccurrence? current;
  final String today;

  Future<void> _run(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() action,
    String done,
  ) async {
    try {
      await action();
      refreshRecurringData(ref);
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(ErrorText.friendly(error, action: 'update this')),
          ),
        );
      }
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Delete "${rule.title}"?',
            '"${rule.title}" মুছে ফেলবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'The rule and its pending months will be removed, so the app '
                'will stop asking. Money already confirmed stays in your '
                'transactions and balances.\n\nThis cannot be undone.',
            'নিয়মটা আর এর বাকি মাসগুলো সরিয়ে ফেলা হবে, ফলে অ্যাপ আর '
                'জিজ্ঞেস করবে না। আগেই নিশ্চিত করা টাকা আপনার লেনদেন আর '
                'ব্যালেন্সে থেকে যাবে।\n\nএটি আর ফেরানো যাবে না।',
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
            child: Text(dialogContext.tr('Delete', 'মুছে ফেলুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await _run(
      context,
      ref,
      () => ref.read(recurringRepositoryProvider).deleteRule(rule.id),
      context.tr(
        '"${rule.title}" deleted.',
        '"${rule.title}" মুছে ফেলা হয়েছে।',
      ),
    );
  }

  String _currentStatus(BuildContext context) {
    final occurrence = current;
    if (!rule.isActive) {
      return context.tr('Paused — not asking', 'বন্ধ আছে — জিজ্ঞেস করছে না');
    }
    if (occurrence == null) {
      return context.tr('Asking from this month', 'এই মাস থেকে জিজ্ঞেস করবে');
    }
    switch (occurrence.status) {
      case OccurrenceStatus.pending:
        return RecurringMath.pendingLabel(
          RecurringItem(rule: rule, occurrence: occurrence),
          today,
          bangla: context.isBangla,
        );
      case OccurrenceStatus.confirmed:
        final amount = occurrence.confirmedAmountMinor;
        final on = occurrence.confirmedOn;
        return context.tr(
          'Confirmed this month'
              '${amount == null ? '' : ': ${Money.format(amount)}'}'
              '${on == null ? '' : ' on ${AppDates.display(AppDates.fromDb(on))}'}'
              '${occurrence.confirmedAccountName == null ? '' : ' · ${occurrence.confirmedAccountName}'}',
          'এই মাসে নিশ্চিত করা হয়েছে'
              '${amount == null ? '' : ': ${Money.format(amount)}'}'
              '${on == null ? '' : ' ${AppDates.display(AppDates.fromDb(on))}-এ'}'
              '${occurrence.confirmedAccountName == null ? '' : ' · ${occurrence.confirmedAccountName}'}',
        );
      case OccurrenceStatus.skipped:
        return context.tr('Skipped this month', 'এই মাস বাদ দেওয়া হয়েছে');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final occurrence = current;
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          child: Icon(
            rule.kind == TransactionType.income
                ? Icons.arrow_downward
                : Icons.arrow_upward,
          ),
        ),
        title: Text(
          rule.title,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            context.tr(rule.kind.label, switch (rule.kind) {
              TransactionType.income => 'আয়',
              TransactionType.expense => 'খরচ',
              TransactionType.transfer => 'ট্রান্সফার',
              TransactionType.loanOut => 'দেনা-পাওনা (গেছে)',
              TransactionType.loanIn => 'দেনা-পাওনা (এসেছে)',
              TransactionType.adjustmentIn => 'ক্যাশ মিলানো (বেড়েছে)',
              TransactionType.adjustmentOut => 'ক্যাশ মিলানো (কমেছে)',
            }),
            if (rule.amountMinor != null) Money.format(rule.amountMinor!),
            if (rule.amountVaries)
              context.tr('amount varies', 'টাকার পরিমাণ বদলায়'),
            if (rule.dayOfMonth != null)
              context.tr('day ${rule.dayOfMonth}', '${rule.dayOfMonth} তারিখ'),
            if (rule.isFlexibleDay) context.tr('any day', 'যেকোনো দিন'),
            if (rule.categoryName != null) rule.categoryName!,
            if (rule.accountName != null) rule.accountName!,
            RecurringMath.nextExpectedLabel(
              rule,
              occurrence,
              today,
              bangla: context.isBangla,
            ),
            _currentStatus(context),
          ].join(' · '),
        ),
        isThreeLine: true,
        onTap: () async {
          await context.push(AppRoutes.recurringRuleForm, extra: rule);
          ref.invalidate(recurringOverviewProvider);
        },
        trailing: PopupMenuButton<String>(
          onSelected: (value) async {
            final repository = ref.read(recurringRepositoryProvider);
            switch (value) {
              case 'edit':
                await context.push(AppRoutes.recurringRuleForm, extra: rule);
                ref.invalidate(recurringOverviewProvider);
              case 'pause':
                await _run(
                  context,
                  ref,
                  () => repository.setActive(rule.id, false),
                  context.tr(
                    '"${rule.title}" paused.',
                    '"${rule.title}" বন্ধ করা হয়েছে।',
                  ),
                );
              case 'resume':
                await _run(
                  context,
                  ref,
                  () => repository.setActive(rule.id, true),
                  context.tr(
                    '"${rule.title}" resumed.',
                    '"${rule.title}" আবার চালু করা হয়েছে।',
                  ),
                );
              case 'unskip':
                if (occurrence != null) {
                  await _run(
                    context,
                    ref,
                    () => repository.unskip(occurrence.id),
                    context.tr(
                      '"${rule.title}" will ask again this month.',
                      '"${rule.title}" এই মাসে আবার জিজ্ঞেস করবে।',
                    ),
                  );
                }
              case 'undo':
                if (occurrence != null) {
                  await _run(
                    context,
                    ref,
                    () => repository.undoConfirmation(occurrence.id),
                    context.tr(
                      'Confirmation undone. The posted transaction was '
                          'removed and this month asks again.',
                      'নিশ্চিত করা ফেরানো হয়েছে। পোস্ট করা লেনদেন সরিয়ে '
                          'ফেলা হয়েছে এবং এই মাসে আবার জিজ্ঞেস করবে।',
                    ),
                  );
                }
              case 'delete':
                await _delete(context, ref);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'edit',
              child: Text(context.tr('Edit', 'এডিট করুন')),
            ),
            if (rule.isActive)
              PopupMenuItem(
                value: 'pause',
                child: Text(context.tr('Pause', 'বন্ধ করুন')),
              )
            else
              PopupMenuItem(
                value: 'resume',
                child: Text(context.tr('Resume', 'আবার চালু করুন')),
              ),
            if (occurrence?.status == OccurrenceStatus.skipped)
              PopupMenuItem(
                value: 'unskip',
                child: Text(
                  context.tr(
                    'Undo skip (ask again)',
                    'বাদ দেওয়া ফেরান (আবার জিজ্ঞেস করুন)',
                  ),
                ),
              ),
            if (occurrence?.status == OccurrenceStatus.confirmed)
              PopupMenuItem(
                value: 'undo',
                child: Text(
                  context.tr('Undo confirmation', 'নিশ্চিত করা ফেরান'),
                ),
              ),
            PopupMenuItem(
              value: 'delete',
              child: Text(context.tr('Delete', 'মুছে ফেলুন')),
            ),
          ],
        ),
      ),
    );
  }
}
