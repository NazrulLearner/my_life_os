import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../data/home_ledger_repository.dart';
import '../../domain/budget_month.dart';
import '../../domain/home_ledger.dart';
import '../providers/home_ledger_provider.dart';

/// Shared pieces of Barir hishab: translated labels, the
/// separate-book banner, entry tiles, budget bars, and the
/// remittance picker / budget sheets.

String homeKindLabel(BuildContext context, HomeEntryKind kind) {
  return switch (kind) {
    HomeEntryKind.income => context.tr('Income', 'আয়'),
    HomeEntryKind.expense => context.tr('Expense', 'খরচ'),
    HomeEntryKind.opening => context.tr('Opening balance', 'শুরুর ব্যালেন্স'),
  };
}

String homeCategoryLabel(BuildContext context, String code) {
  final category = HomeCategory.byCode(code);
  if (category == null) return code;
  return context.tr(category.labelEn, category.labelBn);
}

IconData homeCategoryIcon(String code) {
  return switch (code) {
    'bazar' => Icons.shopping_basket_outlined,
    'rent' => Icons.home_outlined,
    'electricity' => Icons.bolt_outlined,
    'gas' => Icons.local_fire_department_outlined,
    'water' => Icons.water_drop_outlined,
    'internet' => Icons.wifi_outlined,
    'mobile' => Icons.phone_android_outlined,
    'medicine' => Icons.medication_outlined,
    'education' => Icons.school_outlined,
    'transport' => Icons.directions_bus_outlined,
    'remittance' => Icons.send_outlined,
    'opening_balance' => Icons.account_balance_wallet_outlined,
    _ => Icons.category_outlined,
  };
}

/// '12 Jan 2027' for a 'YYYY-MM-DD', Bangla month in Bangla mode.
String homeDateText(BuildContext context, String dbDate) {
  final date = AppDates.fromDb(dbDate);
  return context.tr(
    AppDates.display(date),
    '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
  );
}

/// Month + year label, e.g. 'January 2027' / 'জানুয়ারি 2027'.
String homeMonthLabel(BuildContext context, BudgetMonth month) {
  const en = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const bn = [
    'জানুয়ারি',
    'ফেব্রুয়ারি',
    'মার্চ',
    'এপ্রিল',
    'মে',
    'জুন',
    'জুলাই',
    'আগস্ট',
    'সেপ্টেম্বর',
    'অক্টোবর',
    'নভেম্বর',
    'ডিসেম্বর',
  ];
  return context.tr(
    '${en[month.month - 1]} ${month.year}',
    '${bn[month.month - 1]} ${month.year}',
  );
}

String homeMoney(int minor) => Money.format(minor, currency: 'BDT');

/// The banner that keeps the two books apart in the person's
/// mind: this is the family's BDT book, not personal finance.
class HomeSeparateBanner extends StatelessWidget {
  const HomeSeparateBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: scheme.secondaryContainer.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.home_outlined,
            size: 20,
            color: scheme.onSecondaryContainer,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.tr(
                'Barir hishab is the family book at home, in BDT. '
                    'It is separate from your personal finance: '
                    'nothing here changes your account balances, '
                    'budgets or reports.',
                'বাড়ির হিসাব হলো বাড়ির পরিবারের খাতা, টাকায় (BDT)। '
                    'এটি আপনার ব্যক্তিগত হিসাব থেকে আলাদা: এখানকার '
                    'কিছুই আপনার অ্যাকাউন্টের ব্যালেন্স, বাজেট বা '
                    'রিপোর্ট বদলায় না।',
              ),
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.onSecondaryContainer),
            ),
          ),
        ],
      ),
    );
  }
}

/// One entry row. Linked entries carry a remittance chip so it
/// is always clear where the money came from and why amount /
/// date / member cannot be edited here.
class HomeEntryTile extends StatelessWidget {
  const HomeEntryTile({
    super.key,
    required this.entry,
    required this.onTap,
    required this.onDelete,
  });

  final HomeEntry entry;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final color = switch (entry.kind) {
      HomeEntryKind.income => colors.income,
      HomeEntryKind.expense => colors.expense,
      HomeEntryKind.opening => colors.transfer,
    };
    final sign = entry.kind == HomeEntryKind.expense ? '−' : '+';
    final subtitleParts = [
      if (entry.memberName.trim().isNotEmpty) entry.memberName.trim(),
      if ((entry.note ?? '').trim().isNotEmpty) entry.note!.trim(),
    ];
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: color.withValues(alpha: 0.14),
          child: Icon(
            homeCategoryIcon(entry.categoryCode),
            color: color,
            size: 20,
          ),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                homeCategoryLabel(context, entry.categoryCode),
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (entry.isRemittanceLinked) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colors.transfer.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  context.tr('From remittance', 'রেমিট্যান্স থেকে'),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.transfer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
        subtitle: subtitleParts.isEmpty
            ? null
            : Text(
                subtitleParts.join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '$sign${homeMoney(entry.amountMinor)}',
              style: theme.textTheme.titleSmall?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              tooltip: entry.isRemittanceLinked
                  ? context.tr(
                      'Remove from Barir hishab',
                      'বাড়ির হিসাব থেকে সরান',
                    )
                  : context.tr('Delete', 'মুছুন'),
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }
}

/// Budget vs actual bar for one category. Red and labelled
/// when over budget; the numbers are always shown, never only
/// the bar.
class HomeBudgetBar extends StatelessWidget {
  const HomeBudgetBar({super.key, required this.line, required this.onTap});

  final HomeBudgetLine line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final over = line.isOverBudget;
    final barColor = over ? colors.expense : colors.income;
    final fraction = line.fractionUsed;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  homeCategoryIcon(line.categoryCode),
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    homeCategoryLabel(context, line.categoryCode),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    line.hasBudget
                        ? '${homeMoney(line.spentMinor)} / ${homeMoney(line.budgetMinor!)}'
                        : homeMoney(line.spentMinor),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: over ? colors.expense : null,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            if (fraction != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: LinearProgressIndicator(
                  value: fraction.clamp(0.0, 1.0),
                  minHeight: 8,
                  backgroundColor: barColor.withValues(alpha: 0.15),
                  valueColor: AlwaysStoppedAnimation(barColor),
                ),
              ),
            const SizedBox(height: 4),
            Text(
              !line.hasBudget
                  ? context.tr(
                      'No budget set — tap to set one',
                      'বাজেট নেই — বসাতে ট্যাপ করুন',
                    )
                  : over
                  ? context.tr(
                      'Over budget by ${homeMoney(-line.remainingMinor!)}',
                      'বাজেটের চেয়ে ${homeMoney(-line.remainingMinor!)} বেশি খরচ',
                    )
                  : context.tr(
                      '${homeMoney(line.remainingMinor!)} left',
                      '${homeMoney(line.remainingMinor!)} বাকি',
                    ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: over
                    ? colors.expense
                    : theme.colorScheme.onSurfaceVariant,
                fontWeight: over ? FontWeight.w700 : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Picker of remittances not yet in the home book. Confirming
/// one adds its received BDT amount once as home income.
/// Returns true when an entry was added.
Future<bool> showHomeRemittancePicker(
  BuildContext context,
  List<HomeRemittanceCandidate> candidates,
) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _RemittancePickerSheet(candidates: candidates),
  );
  return result ?? false;
}

class _RemittancePickerSheet extends ConsumerStatefulWidget {
  const _RemittancePickerSheet({required this.candidates});

  final List<HomeRemittanceCandidate> candidates;

  @override
  ConsumerState<_RemittancePickerSheet> createState() =>
      _RemittancePickerSheetState();
}

class _RemittancePickerSheetState
    extends ConsumerState<_RemittancePickerSheet> {
  bool _isSaving = false;

  Future<void> _confirm(HomeRemittanceCandidate candidate) async {
    // Double-tap guard: the repository re-checks the link too,
    // but one tap should mean one attempt.
    if (_isSaving) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr('Add to Barir hishab?', 'বাড়ির হিসাবে যোগ করবেন?'),
        ),
        content: Text(
          dialogContext.tr(
            '${homeMoney(candidate.amountReceivedMinor)} received by '
                '${candidate.receiverName} on '
                '${homeDateText(dialogContext, candidate.entryDate)} '
                'will be added once as home income.'
                '${candidate.isReceived ? '' : '\n\nThis remittance is not marked received yet — only add it if the money has reached home.'}'
                '\n\nYour personal accounts do not change. If you '
                'later edit this remittance, the home entry '
                'follows it.',
            '${candidate.receiverName} ${homeDateText(dialogContext, candidate.entryDate)} '
                'তারিখে পেয়েছেন ${homeMoney(candidate.amountReceivedMinor)} — '
                'এটি একবার বাড়ির আয় হিসেবে যোগ হবে।'
                '${candidate.isReceived ? '' : '\n\nএই রেমিট্যান্স এখনো "পৌঁছেছে" হিসেবে চিহ্নিত নয় — টাকা বাড়িতে পৌঁছালে তবেই যোগ করুন।'}'
                '\n\nআপনার ব্যক্তিগত অ্যাকাউন্ট বদলাবে না। পরে এই '
                'রেমিট্যান্স বদলালে বাড়ির হিসাবও সেই অনুযায়ী বদলাবে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Add', 'যোগ করুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(homeLedgerRepositoryProvider)
          .addFromRemittance(candidate.remittanceId);
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidHomeLedgerException
                  ? error.message
                  : ErrorText.friendly(error, action: 'add the remittance'),
              'রেমিট্যান্সটি যোগ করা যায়নি। আবার চেষ্টা করুন।',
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
    final today = AppDates.today();
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('Add from remittance', 'রেমিট্যান্স থেকে যোগ করুন'),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr(
                'Remittances not yet in Barir hishab. Each one can '
                    'be added only once.',
                'যে রেমিট্যান্সগুলো এখনো বাড়ির হিসাবে নেই। প্রতিটি '
                    'শুধু একবারই যোগ করা যাবে।',
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (widget.candidates.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  context.tr(
                    'Every remittance is already in Barir hishab, '
                        'or there are no remittances yet.',
                    'সব রেমিট্যান্স ইতিমধ্যে বাড়ির হিসাবে আছে, অথবা '
                        'এখনো কোনো রেমিট্যান্স নেই।',
                  ),
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.candidates.length,
                  itemBuilder: (context, index) {
                    final candidate = widget.candidates[index];
                    final refusal = HomeRemittanceLink.refusalReason(
                      candidate,
                      today,
                    );
                    return ListTile(
                      enabled: refusal == null && !_isSaving,
                      leading: const CircleAvatar(
                        child: Icon(Icons.send_outlined, size: 20),
                      ),
                      title: Text(
                        '${candidate.receiverName} · '
                        '${homeMoney(candidate.amountReceivedMinor)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        [
                          context.tr(
                            'Sent ${homeDateText(context, candidate.sentOn)}',
                            'পাঠানো ${homeDateText(context, candidate.sentOn)}',
                          ),
                          if (candidate.receivedOn != null)
                            context.tr(
                              'Received ${homeDateText(context, candidate.receivedOn!)}',
                              'পৌঁছেছে ${homeDateText(context, candidate.receivedOn!)}',
                            )
                          else
                            context.tr(
                              'Not marked received',
                              'পৌঁছেছে চিহ্নিত নয়',
                            ),
                          if (refusal != null)
                            context.tr(
                              'Dated in the future — add it when the money reaches home',
                              'তারিখ ভবিষ্যতে — টাকা বাড়িতে পৌঁছালে যোগ করুন',
                            ),
                        ].join(' · '),
                      ),
                      trailing: const Icon(Icons.add_circle_outline),
                      onTap: refusal == null ? () => _confirm(candidate) : null,
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Set / change / remove one category's budget for one month.
/// Returns true when something changed.
Future<bool> showHomeBudgetSheet(
  BuildContext context, {
  required BudgetMonth month,
  required String categoryCode,
  required int? currentMinor,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => _BudgetSheet(
      month: month,
      categoryCode: categoryCode,
      currentMinor: currentMinor,
    ),
  );
  return result ?? false;
}

class _BudgetSheet extends ConsumerStatefulWidget {
  const _BudgetSheet({
    required this.month,
    required this.categoryCode,
    required this.currentMinor,
  });

  final BudgetMonth month;
  final String categoryCode;
  final int? currentMinor;

  @override
  ConsumerState<_BudgetSheet> createState() => _BudgetSheetState();
}

class _BudgetSheetState extends ConsumerState<_BudgetSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: widget.currentMinor == null
          ? ''
          : Money.toPlainText(widget.currentMinor!),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return; // double-tap guard
    if (!_formKey.currentState!.validate()) return;
    final amountMinor = Money.parseToMinor(_amountController.text.trim());
    if (amountMinor == null || amountMinor <= 0) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(homeLedgerRepositoryProvider)
          .setBudget(
            categoryCode: widget.categoryCode,
            month: widget.month,
            amountMinor: amountMinor,
          );
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _remove() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    try {
      await ref
          .read(homeLedgerRepositoryProvider)
          .deleteBudget(categoryCode: widget.categoryCode, month: widget.month);
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      _showError(error);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            error is InvalidHomeLedgerException
                ? error.message
                : ErrorText.friendly(error, action: 'save the budget'),
            'বাজেট সেভ করা যায়নি। আবার চেষ্টা করুন।',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          0,
          16,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.tr(
                  '${homeCategoryLabel(context, widget.categoryCode)} budget',
                  '${homeCategoryLabel(context, widget.categoryCode)} বাজেট',
                ),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                homeMonthLabel(context, widget.month),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                ],
                decoration: InputDecoration(
                  labelText: context.tr(
                    'Monthly budget (BDT)',
                    'মাসিক বাজেট (BDT)',
                  ),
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
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (widget.currentMinor != null)
                    TextButton(
                      onPressed: _isSaving ? null : _remove,
                      child: Text(
                        context.tr('Remove budget', 'বাজেট সরান'),
                        style: TextStyle(color: theme.colorScheme.error),
                      ),
                    ),
                  FilledButton(
                    onPressed: _isSaving ? null : _save,
                    child: Text(context.tr('Save budget', 'বাজেট সেভ করুন')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
