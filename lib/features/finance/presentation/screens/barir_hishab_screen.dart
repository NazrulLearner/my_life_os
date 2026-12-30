import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/i18n/language_scope.dart';
import '../../../../core/theme/finance_colors.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../routing/app_routes.dart';
import '../../data/home_ledger_repository.dart';
import '../../domain/budget_month.dart';
import '../../domain/home_ledger.dart';
import '../providers/home_ledger_provider.dart';
import '../widgets/home_ledger_widgets.dart';

/// Barir hishab: the family book at home (BDT), month by month.
///
/// Separate from personal finance — the banner says so, and
/// nothing here writes a transaction. The month shows income,
/// expense, carry-forward from earlier months and the closing
/// balance (all derived), category and member totals, monthly
/// category budgets vs actual, and the entries grouped by date.
/// Remittances can be added once as home income from the
/// picker; linked entries mirror their remittance.
class BarirHishabScreen extends ConsumerStatefulWidget {
  const BarirHishabScreen({super.key});

  @override
  ConsumerState<BarirHishabScreen> createState() => _BarirHishabScreenState();
}

class _BarirHishabScreenState extends ConsumerState<BarirHishabScreen> {
  late BudgetMonth _month;
  String _query = '';
  String? _memberFilter;
  String? _categoryFilter;
  bool _isBusy = false;

  @override
  void initState() {
    super.initState();
    _month = BudgetMonth.fromDate(DateTime.now());
  }

  bool get _isCurrentMonth => _month.key == AppDates.today().substring(0, 7);

  void _moveMonth(int delta) {
    final moved = delta < 0 ? _month.previous : _month.next;
    if (moved != null) setState(() => _month = moved);
  }

  Future<void> _openForm({Object? extra}) async {
    await context.push(AppRoutes.homeEntryForm, extra: extra);
    if (mounted) refreshHomeLedgerData(ref);
  }

  Future<void> _addFromRemittance(HomeLedgerOverview overview) async {
    final added = await showHomeRemittancePicker(
      context,
      overview.unlinkedRemittances,
    );
    if (!mounted) return;
    refreshHomeLedgerData(ref);
    if (added) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Added to Barir hishab', 'বাড়ির হিসাবে যোগ হয়েছে'),
          ),
        ),
      );
    }
  }

  Future<void> _confirmDelete(HomeEntry entry) async {
    final linked = entry.isRemittanceLinked;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          linked
              ? dialogContext.tr(
                  'Remove from Barir hishab?',
                  'বাড়ির হিসাব থেকে সরাবেন?',
                )
              : dialogContext.tr('Delete this entry?', 'এই এন্ট্রি মুছবেন?'),
        ),
        content: Text(
          linked
              ? dialogContext.tr(
                  'This removes the ${homeMoney(entry.amountMinor)} '
                      'home income entry only. The remittance '
                      'itself and your personal accounts do not '
                      'change, and you can add the remittance '
                      'again later.',
                  'এতে শুধু ${homeMoney(entry.amountMinor)}-এর বাড়ির '
                      'আয়ের এন্ট্রি সরবে। রেমিট্যান্সটি ও আপনার '
                      'ব্যক্তিগত অ্যাকাউন্ট বদলাবে না, এবং পরে আবার '
                      'রেমিট্যান্সটি যোগ করতে পারবেন।',
                )
              : dialogContext.tr(
                  '${homeCategoryLabel(dialogContext, entry.categoryCode)} · '
                      '${homeMoney(entry.amountMinor)} · '
                      '${homeDateText(dialogContext, entry.occurredOn)}'
                      '\n\nThis permanently deletes the entry from '
                      'the home book. Your personal finance is '
                      'not affected.',
                  '${homeCategoryLabel(dialogContext, entry.categoryCode)} · '
                      '${homeMoney(entry.amountMinor)} · '
                      '${homeDateText(dialogContext, entry.occurredOn)}'
                      '\n\nএটি বাড়ির খাতা থেকে স্থায়ীভাবে মুছে যাবে। '
                      'আপনার ব্যক্তিগত হিসাব বদলাবে না।',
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
            child: Text(
              linked
                  ? dialogContext.tr('Remove', 'সরান')
                  : dialogContext.tr('Delete', 'মুছুন'),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _isBusy) return;
    setState(() => _isBusy = true);
    try {
      await ref.read(homeLedgerRepositoryProvider).deleteEntry(entry.id);
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            linked
                ? context.tr(
                    'Removed from Barir hishab. The remittance is untouched.',
                    'বাড়ির হিসাব থেকে সরানো হয়েছে। রেমিট্যান্সটি অপরিবর্তিত।',
                  )
                : context.tr('Entry deleted', 'এন্ট্রি মুছে গেছে'),
          ),
        ),
      );
    } catch (error) {
      _showError(error, 'delete the entry');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  Future<void> _copyPreviousBudgets() async {
    if (_isBusy) return;
    final previous = _month.previous;
    if (previous == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          dialogContext.tr(
            'Copy previous month budgets?',
            'আগের মাসের বাজেট আনবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'Budgets from ${homeMonthLabel(dialogContext, previous)} '
                'will be copied to ${homeMonthLabel(dialogContext, _month)}, '
                'replacing any budget already set for the same '
                'category this month.',
            '${homeMonthLabel(dialogContext, previous)}-এর বাজেট '
                '${homeMonthLabel(dialogContext, _month)}-এ আনা হবে; '
                'একই ক্যাটাগরিতে এই মাসে বাজেট থাকলে তা বদলে যাবে।',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.tr('Cancel', 'বাতিল')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.tr('Copy', 'আনুন')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _isBusy = true);
    try {
      final count = await ref
          .read(homeLedgerRepositoryProvider)
          .copyPreviousMonthBudgets(_month);
      refreshHomeLedgerData(ref);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            count == 0
                ? context.tr(
                    'The previous month has no budgets to copy.',
                    'আগের মাসে আনার মতো কোনো বাজেট নেই।',
                  )
                : context.tr(
                    '$count budget${count == 1 ? '' : 's'} copied.',
                    '$countটি বাজেট আনা হয়েছে।',
                  ),
          ),
        ),
      );
    } catch (error) {
      _showError(error, 'copy the budgets');
    } finally {
      if (mounted) setState(() => _isBusy = false);
    }
  }

  void _showError(Object error, String action) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.tr(
            error is InvalidHomeLedgerException
                ? error.message
                : ErrorText.friendly(error, action: action),
            'কাজটি করা যায়নি। আবার চেষ্টা করুন।',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final overview = ref.watch(homeLedgerOverviewProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Barir hishab', 'বাড়ির হিসাব')),
        actions: [
          if (!_isCurrentMonth)
            TextButton(
              onPressed: () =>
                  setState(() => _month = BudgetMonth.fromDate(DateTime.now())),
              child: Text(context.tr('Today', 'আজ')),
            ),
        ],
      ),
      body: overview.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load Barir hishab'),
            'বাড়ির হিসাব লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(homeLedgerOverviewProvider),
        ),
        data: (data) => _body(context, data),
      ),
      floatingActionButton: overview.value == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _showAddMenu(overview.value!),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add', 'যোগ করুন')),
            ),
    );
  }

  Future<void> _showAddMenu(HomeLedgerOverview overview) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.arrow_upward),
              title: Text(sheetContext.tr('Add expense', 'খরচ যোগ করুন')),
              onTap: () => Navigator.pop(sheetContext, 'expense'),
            ),
            ListTile(
              leading: const Icon(Icons.arrow_downward),
              title: Text(sheetContext.tr('Add income', 'আয় যোগ করুন')),
              onTap: () => Navigator.pop(sheetContext, 'income'),
            ),
            ListTile(
              leading: const Icon(Icons.send_outlined),
              title: Text(
                sheetContext.tr(
                  'Add from remittance',
                  'রেমিট্যান্স থেকে যোগ করুন',
                ),
              ),
              subtitle: Text(
                sheetContext.tr(
                  '${overview.unlinkedRemittances.length} not yet added',
                  '${overview.unlinkedRemittances.length}টি এখনো যোগ হয়নি',
                ),
              ),
              onTap: () => Navigator.pop(sheetContext, 'remittance'),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined),
              title: Text(
                sheetContext.tr('Opening balance', 'শুরুর ব্যালেন্স'),
              ),
              onTap: () => Navigator.pop(sheetContext, 'opening'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'expense':
        await _openForm(extra: HomeEntryKind.expense);
      case 'income':
        await _openForm(extra: HomeEntryKind.income);
      case 'opening':
        await _openForm(extra: HomeEntryKind.opening);
      case 'remittance':
        await _addFromRemittance(overview);
    }
  }

  Widget _body(BuildContext context, HomeLedgerOverview data) {
    final theme = Theme.of(context);
    final summary = HomeMonthSummary.from(data.entries, _month);
    final breakdown = HomeMonthBreakdown.from(summary.entries);
    final budgetLines = homeBudgetLines(
      budgets: data.budgets,
      monthEntries: summary.entries,
      monthKey: _month.key,
    );
    final filtered = filterHomeEntries(
      summary.entries,
      query: _query,
      member: _memberFilter,
      categoryCode: _categoryFilter,
    );
    final membersInMonth = [
      for (final total in breakdown.byMember)
        if (total.memberName.isNotEmpty) total.memberName,
    ];
    final categoriesInMonth = {
      for (final entry in summary.entries) entry.categoryCode,
    }.toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        const HomeSeparateBanner(),
        const SizedBox(height: 16),
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.chevron_left),
              tooltip: context.tr('Previous month', 'আগের মাস'),
              onPressed: _month.hasPrevious ? () => _moveMonth(-1) : null,
            ),
            Expanded(
              child: Text(
                homeMonthLabel(context, _month),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              icon: const Icon(Icons.chevron_right),
              tooltip: context.tr('Next month', 'পরের মাস'),
              onPressed: _month.hasNext ? () => _moveMonth(1) : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _SummaryCard(summary: summary),
        const SizedBox(height: 20),
        _SectionTitle(
          title: context.tr('Monthly budgets', 'মাসিক বাজেট'),
          actionLabel: context.tr(
            'Copy previous month',
            'আগের মাসের বাজেট আনুন',
          ),
          onAction: _isBusy ? null : _copyPreviousBudgets,
        ),
        const SizedBox(height: 4),
        if (budgetLines.isEmpty)
          Text(
            context.tr(
              'No budgets or spending this month yet. Tap a '
                  'category below to set a budget.',
              'এই মাসে এখনো বাজেট বা খরচ নেই। বাজেট বসাতে নিচের '
                  'ক্যাটাগরিতে ট্যাপ করুন।',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        for (final line in budgetLines)
          HomeBudgetBar(
            line: line,
            onTap: () async {
              final changed = await showHomeBudgetSheet(
                context,
                month: _month,
                categoryCode: line.categoryCode,
                currentMinor: line.budgetMinor,
              );
              if (changed && mounted) refreshHomeLedgerData(ref);
            },
          ),
        // Categories with neither budget nor spending stay
        // reachable for setting a budget ahead of time.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final category in HomeCategory.expenseCategories)
              if (!budgetLines.any((l) => l.categoryCode == category.code))
                ActionChip(
                  avatar: Icon(homeCategoryIcon(category.code), size: 16),
                  label: Text(
                    context.tr(
                      '${homeCategoryLabel(context, category.code)} budget',
                      '${homeCategoryLabel(context, category.code)} বাজেট',
                    ),
                  ),
                  onPressed: () async {
                    final changed = await showHomeBudgetSheet(
                      context,
                      month: _month,
                      categoryCode: category.code,
                      currentMinor: null,
                    );
                    if (changed && mounted) refreshHomeLedgerData(ref);
                  },
                ),
          ],
        ),
        if (breakdown.expenseByCategory.isNotEmpty) ...[
          const SizedBox(height: 20),
          _SectionTitle(
            title: context.tr('Expense by category', 'ক্যাটাগরি অনুযায়ী খরচ'),
          ),
          const SizedBox(height: 4),
          for (final total in breakdown.expenseByCategory)
            _TotalRow(
              icon: homeCategoryIcon(total.categoryCode),
              label: homeCategoryLabel(context, total.categoryCode),
              amountMinor: total.totalMinor,
              color: FinanceColors.of(context).expense,
            ),
        ],
        if (breakdown.byMember.isNotEmpty) ...[
          const SizedBox(height: 20),
          _SectionTitle(title: context.tr('Member-wise', 'সদস্য অনুযায়ী')),
          const SizedBox(height: 4),
          for (final total in breakdown.byMember) _MemberRow(total: total),
        ],
        const SizedBox(height: 20),
        _SectionTitle(title: context.tr('Entries', 'এন্ট্রি')),
        const SizedBox(height: 8),
        TextField(
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: context.tr(
              'Search member, note or category',
              'সদস্য, নোট বা ক্যাটাগরি খুঁজুন',
            ),
            border: const OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
        if (membersInMonth.length > 1 || categoriesInMonth.length > 1) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilterChip(
                label: Text(context.tr('All members', 'সব সদস্য')),
                selected: _memberFilter == null,
                onSelected: (_) => setState(() => _memberFilter = null),
              ),
              for (final member in membersInMonth)
                FilterChip(
                  label: Text(member),
                  selected: _memberFilter == member,
                  onSelected: (selected) =>
                      setState(() => _memberFilter = selected ? member : null),
                ),
              FilterChip(
                label: Text(context.tr('All categories', 'সব ক্যাটাগরি')),
                selected: _categoryFilter == null,
                onSelected: (_) => setState(() => _categoryFilter = null),
              ),
              for (final code in categoriesInMonth)
                FilterChip(
                  label: Text(homeCategoryLabel(context, code)),
                  selected: _categoryFilter == code,
                  onSelected: (selected) =>
                      setState(() => _categoryFilter = selected ? code : null),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (summary.entries.isEmpty)
          _EmptyMonth(
            onAddExpense: () => _openForm(extra: HomeEntryKind.expense),
            onAddRemittance: () => _addFromRemittance(data),
          )
        else if (filtered.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: Text(
              context.tr(
                'No entries match the search/filter.',
                'খোঁজ/ফিল্টারে কোনো এন্ট্রি মেলেনি।',
              ),
            ),
          )
        else
          ..._groupedEntries(context, filtered),
      ],
    );
  }

  List<Widget> _groupedEntries(BuildContext context, List<HomeEntry> entries) {
    final theme = Theme.of(context);
    final groups = <String, List<HomeEntry>>{};
    for (final entry in entries) {
      groups.putIfAbsent(entry.occurredOn, () => []).add(entry);
    }
    return [
      for (final group in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 10, 2, 6),
          child: Text(
            homeDateText(context, group.key),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final entry in group.value)
          HomeEntryTile(
            entry: entry,
            onTap: () => _openForm(extra: entry),
            onDelete: () => _confirmDelete(entry),
          ),
      ],
    ];
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.actionLabel, this.onAction});

  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        if (actionLabel != null)
          Flexible(
            child: TextButton(
              onPressed: onAction,
              child: Text(
                actionLabel!,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
              ),
            ),
          ),
      ],
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final HomeMonthSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    Widget row(String label, int minor, {Color? color, bool bold = false}) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: bold ? FontWeight.w800 : null,
                ),
              ),
            ),
            Text(
              homeMoney(minor),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          children: [
            row(
              context.tr(
                'Balance at month start (carry-forward)',
                'মাসের শুরুর ব্যালেন্স',
              ),
              summary.carryForwardMinor,
            ),
            if (summary.openingMinor != 0)
              row(
                context.tr('Opening balance added', 'শুরুর ব্যালেন্স যোগ'),
                summary.openingMinor,
                color: colors.transfer,
              ),
            row(
              context.tr('Income', 'আয়'),
              summary.incomeMinor,
              color: colors.income,
            ),
            row(
              context.tr('Expense', 'খরচ'),
              summary.expenseMinor,
              color: colors.expense,
            ),
            const Divider(height: 18),
            row(
              context.tr('Balance at month end', 'মাসের শেষের ব্যালেন্স'),
              summary.closingMinor,
              bold: true,
            ),
          ],
        ),
      ),
    );
  }
}

class _TotalRow extends StatelessWidget {
  const _TotalRow({
    required this.icon,
    required this.label,
    required this.amountMinor,
    required this.color,
  });

  final IconData icon;
  final String label;
  final int amountMinor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          Text(
            homeMoney(amountMinor),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.total});

  final HomeMemberTotal total;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final parts = [
      if (total.openingMinor != 0)
        context.tr(
          'Opening ${homeMoney(total.openingMinor)}',
          'শুরুর ${homeMoney(total.openingMinor)}',
        ),
      if (total.incomeMinor != 0)
        context.tr(
          'Income ${homeMoney(total.incomeMinor)}',
          'আয় ${homeMoney(total.incomeMinor)}',
        ),
      if (total.expenseMinor != 0)
        context.tr(
          'Expense ${homeMoney(total.expenseMinor)}',
          'খরচ ${homeMoney(total.expenseMinor)}',
        ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.person_outline, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  total.memberName.isEmpty
                      ? context.tr('No member', 'সদস্য নেই')
                      : total.memberName,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (parts.isNotEmpty)
                  Text(
                    parts.join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          Text(
            homeMoney(total.netMinor),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: total.netMinor < 0 ? colors.expense : colors.income,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyMonth extends StatelessWidget {
  const _EmptyMonth({
    required this.onAddExpense,
    required this.onAddRemittance,
  });

  final VoidCallback onAddExpense;
  final VoidCallback onAddRemittance;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(
        children: [
          Icon(
            Icons.home_outlined,
            size: 40,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 10),
          Text(
            context.tr(
              'No home entries this month yet.',
              'এই মাসে এখনো বাড়ির কোনো এন্ট্রি নেই।',
            ),
            style: theme.textTheme.titleSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
          Text(
            context.tr(
              'Add bazar, rent and other home costs, or add a '
                  'remittance as home income.',
              'বাজার, ভাড়া ও বাড়ির অন্য খরচ যোগ করুন, অথবা '
                  'রেমিট্যান্স বাড়ির আয় হিসেবে যোগ করুন।',
            ),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            alignment: WrapAlignment.center,
            children: [
              FilledButton.icon(
                onPressed: onAddExpense,
                icon: const Icon(Icons.add),
                label: Text(context.tr('Add expense', 'খরচ যোগ করুন')),
              ),
              OutlinedButton.icon(
                onPressed: onAddRemittance,
                icon: const Icon(Icons.send_outlined),
                label: Text(
                  context.tr(
                    'Add from remittance',
                    'রেমিট্যান্স থেকে যোগ করুন',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});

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
