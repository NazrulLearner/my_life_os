import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/transaction_repository.dart';
import '../../domain/finance_transaction.dart';
import '../../domain/transaction_type.dart';
import '../providers/account_provider.dart';
import '../providers/monthly_report_provider.dart';
import '../providers/transaction_provider.dart';
import '../widgets/transaction_tile.dart';

enum _DatePreset { all, today, week, month, custom }

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  final _searchController = TextEditingController();
  TransactionType? _typeFilter;
  _DatePreset _datePreset = _DatePreset.all;
  DateTimeRange? _customRange;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  DateTimeRange? get _activeDateRange {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (_datePreset) {
      case _DatePreset.all:
        return null;
      case _DatePreset.today:
        return DateTimeRange(start: today, end: today);
      // "This week" and "This month" cover the WHOLE week/month, so
      // upcoming (future-dated) transactions of that period are listed too.
      case _DatePreset.week:
        return DateTimeRange(
          start: AppDates.startOfWeek(today),
          end: AppDates.endOfWeek(today),
        );
      case _DatePreset.month:
        return DateTimeRange(
          start: AppDates.startOfMonth(today),
          end: AppDates.endOfMonth(today),
        );
      case _DatePreset.custom:
        return _customRange;
    }
  }

  List<FinanceTransaction> _filter(List<FinanceTransaction> source) {
    final query = _searchController.text.trim().toLowerCase();
    final range = _activeDateRange;
    return source.where((item) {
      if (_typeFilter != null && item.type != _typeFilter) return false;
      if (range != null) {
        final date = DateTime(
          item.occurredOn.year,
          item.occurredOn.month,
          item.occurredOn.day,
        );
        if (date.isBefore(range.start) || date.isAfter(range.end)) return false;
      }
      if (query.isNotEmpty) {
        final searchable = [
          item.note ?? '',
          item.categoryName ?? '',
          item.accountName,
          item.toAccountName ?? '',
          item.type.label,
          switch (item.type) {
            TransactionType.income => 'আয়',
            TransactionType.expense => 'খরচ',
            TransactionType.transfer => 'ট্রান্সফার',
            TransactionType.loanOut => 'দেনা-পাওনা দিয়েছি',
            TransactionType.loanIn => 'দেনা-পাওনা এসেছে',
            TransactionType.adjustmentIn => 'ক্যাশ মিলানো বেড়েছে',
            TransactionType.adjustmentOut => 'ক্যাশ মিলানো কমেছে',
          },
        ].join(' ').toLowerCase();
        if (!searchable.contains(query)) return false;
      }
      return true;
    }).toList();
  }

  Future<void> _chooseCustomRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      initialDateRange:
          _customRange ??
          DateTimeRange(
            start: DateTime(now.year, now.month, 1),
            end: DateTime(now.year, now.month, now.day),
          ),
    );
    if (picked != null) {
      setState(() {
        _customRange = picked;
        _datePreset = _DatePreset.custom;
      });
    }
  }

  Future<void> _openDetails(FinanceTransaction item) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => _TransactionDetails(
        transaction: item,
        onEdit: () => Navigator.pop(
          sheetContext,
          item.type.isLoan
              ? 'loan'
              : item.billId != null
              ? 'bill'
              : item.salarySlipId != null
              ? 'salary'
              : item.type.isAdjustment
              ? 'cash'
              : 'edit',
        ),
        onDelete: () => Navigator.pop(sheetContext, 'delete'),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'loan' && item.loanId != null) {
      await context.push(AppRoutes.loanDetail, extra: item.loanId);
      if (mounted) {
        ref.invalidate(transactionsProvider);
        ref.invalidate(accountsProvider);
      }
    } else if (action == 'bill' && item.billId != null) {
      await context.push(AppRoutes.billDetail, extra: item.billId);
      if (mounted) {
        ref.invalidate(transactionsProvider);
        ref.invalidate(accountsProvider);
      }
    } else if (action == 'salary' && item.salarySlipId != null) {
      await context.push(AppRoutes.salarySlipDetail, extra: item.salarySlipId);
      if (mounted) {
        ref.invalidate(transactionsProvider);
        ref.invalidate(accountsProvider);
      }
    } else if (action == 'cash') {
      await context.push(AppRoutes.cashMilano);
      if (mounted) {
        ref.invalidate(transactionsProvider);
        ref.invalidate(accountsProvider);
      }
    } else if (action == 'edit') {
      await context.push(AppRoutes.transactionForm, extra: item);
      if (mounted) {
        ref.invalidate(transactionsProvider);
        ref.invalidate(monthlyReportProvider);
      }
    } else if (action == 'delete') {
      await _confirmDelete(item);
    }
  }

  Future<void> _confirmDelete(FinanceTransaction item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.tr('Delete transaction?', 'লেনদেন মুছবেন?')),
        content: Text(
          dialogContext.tr(
            'This will permanently delete the ${item.type.label.toLowerCase()} '
                'of ${Money.format(item.amountMinor)}. Account balances will be recalculated.',
            'এতে ${Money.format(item.amountMinor)}-এর '
                '${_typeLabel(dialogContext, item.type)} লেনদেনটি স্থায়ীভাবে '
                'মুছে যাবে। অ্যাকাউন্টের ব্যালেন্স আবার হিসাব করা হবে।',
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
    try {
      await ref.read(transactionRepositoryProvider).delete(item.id);
      ref.invalidate(transactionsProvider);
      ref.invalidate(accountsProvider);
      ref.invalidate(monthlyReportProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Transaction deleted', 'লেনদেন মুছে গেছে')),
        ),
      );
    } on InvalidTransactionException catch (error) {
      if (!mounted) return;
      _showError(
        context.tr(error.message, 'লেনদেনটি মোছা যায়নি। আবার চেষ্টা করুন।'),
      );
    } catch (error) {
      if (!mounted) return;
      _showError(
        context.tr(
          ErrorText.friendly(error, action: 'delete the transaction'),
          'লেনদেনটি মোছা যায়নি। আবার চেষ্টা করুন।',
        ),
      );
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _clearFilters() {
    setState(() {
      _searchController.clear();
      _typeFilter = null;
      _datePreset = _DatePreset.all;
      _customRange = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final transactions = ref.watch(transactionsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Transaction history', 'লেনদেনের ইতিহাস')),
      ),
      body: transactions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load transactions'),
            'লেনদেন লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(transactionsProvider),
        ),
        data: (all) {
          final filtered = _filter(all);
          return Column(
            children: [
              _buildFilters(context),
              Expanded(
                child: all.isEmpty
                    ? _EmptyState(
                        onAdd: () => context.push(AppRoutes.transactionForm),
                      )
                    : filtered.isEmpty
                    ? _NoResults(onClear: _clearFilters)
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                        itemCount: filtered.length,
                        itemBuilder: (context, index) {
                          final item = filtered[index];
                          return TransactionTile(
                            transaction: item,
                            onTap: () => _openDetails(item),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.transactionForm),
        icon: const Icon(Icons.add),
        label: Text(context.tr('Add transaction', 'লেনদেন যোগ করুন')),
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final theme = Theme.of(context);
    final range = _activeDateRange;
    final dateLabel = switch (_datePreset) {
      _DatePreset.all => context.tr('All dates', 'সব তারিখ'),
      _DatePreset.today => context.tr('Today', 'আজ'),
      _DatePreset.week => context.tr('This week', 'এই সপ্তাহ'),
      _DatePreset.month => context.tr('This month', 'এই মাস'),
      _DatePreset.custom =>
        range == null
            ? context.tr('Choose dates', 'তারিখ বেছে নিন')
            : '${_dateLabel(context, range.start)} – ${_dateLabel(context, range.end)}',
    };
    return Material(
      color: theme.colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: context.tr(
                  'Search note, category or account',
                  'নোট, ক্যাটাগরি বা অ্যাকাউন্ট খুঁজুন',
                ),
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: context.tr('Clear search', 'খোঁজ মুছুন'),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      ),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 8),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _filterChip(
                    context.tr('All', 'সব'),
                    _typeFilter == null,
                    () => setState(() => _typeFilter = null),
                  ),
                  for (final type in TransactionType.values)
                    _filterChip(
                      _typeLabel(context, type),
                      _typeFilter == type,
                      () => setState(() => _typeFilter = type),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                const Icon(Icons.calendar_month_outlined, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<_DatePreset>(
                      value: _datePreset,
                      isExpanded: true,
                      items: [
                        DropdownMenuItem(
                          value: _DatePreset.all,
                          child: Text(context.tr('All dates', 'সব তারিখ')),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.today,
                          child: Text(context.tr('Today', 'আজ')),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.week,
                          child: Text(context.tr('This week', 'এই সপ্তাহ')),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.month,
                          child: Text(context.tr('This month', 'এই মাস')),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.custom,
                          child: Text(
                            context.tr('Custom range', 'নিজের মতো তারিখ'),
                          ),
                        ),
                      ],
                      onChanged: (value) {
                        if (value == _DatePreset.custom) {
                          _chooseCustomRange();
                        } else if (value != null) {
                          setState(() => _datePreset = value);
                        }
                      },
                    ),
                  ),
                ),
                if (_datePreset == _DatePreset.custom)
                  Flexible(
                    child: Text(
                      dateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _filterChip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        showCheckmark: false,
      ),
    );
  }
}

class _TransactionDetails extends StatelessWidget {
  const _TransactionDetails({
    required this.transaction,
    required this.onEdit,
    required this.onDelete,
  });

  final FinanceTransaction transaction;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final item = transaction;
    final theme = Theme.of(context);
    final isIncome = item.type == TransactionType.income;
    final isExpense = item.type == TransactionType.expense;
    final colors = FinanceColors.of(context);
    final color = isIncome
        ? colors.income
        : isExpense
        ? colors.expense
        : colors.transfer;
    final sign = item.type.isInflow
        ? '+'
        : item.type.isOutflow
        ? '-'
        : '';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.tr('Transaction details', 'লেনদেনের বিবরণ'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            Center(
              child: Text(
                '$sign${Money.format(item.amountMinor)}',
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 20),
            _detailRow(
              context.tr('Type', 'ধরন'),
              _typeLabel(context, item.type),
            ),
            if (item.categoryName != null)
              _detailRow(
                context.tr('Category', 'ক্যাটাগরি'),
                item.categoryName!,
              ),
            _detailRow(
              context.tr('Date', 'তারিখ'),
              _dateLabel(context, item.occurredOn),
            ),
            _detailRow(
              context.tr('From / Account', 'থেকে / অ্যাকাউন্ট'),
              item.accountName,
            ),
            if (item.toAccountName != null)
              _detailRow(
                context.tr('To account', 'যে অ্যাকাউন্টে'),
                item.toAccountName!,
              ),
            if (item.note != null && item.note!.isNotEmpty)
              _detailRow(context.tr('Note', 'নোট'), item.note!),
            if (item.isFuture)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  context.tr(
                    'Upcoming — not yet counted in account balances.',
                    'আসছে — এখনো অ্যাকাউন্টের ব্যালেন্সে ধরা হয়নি।',
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.upcoming,
                  ),
                ),
              ),
            const SizedBox(height: 20),
            if (item.type.isLoan)
              FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.people_alt_outlined),
                label: Text(
                  context.tr('Open in Dena-Paona', 'দেনা-পাওনায় খুলুন'),
                ),
              )
            else if (item.billId != null)
              FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.payments_outlined),
                label: Text(
                  context.tr('Open in Bill calendar', 'বিল ক্যালেন্ডারে খুলুন'),
                ),
              )
            else if (item.salarySlipId != null)
              FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text(
                  context.tr('Open in Salary slips', 'বেতনের স্লিপে খুলুন'),
                ),
              )
            else if (item.type.isAdjustment)
              FilledButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.balance_outlined),
                label: Text(
                  context.tr('Open in Cash milano', 'ক্যাশ মিলানোয় খুলুন'),
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: onDelete,
                      icon: const Icon(Icons.delete_outline),
                      label: Text(context.tr('Delete', 'মুছুন')),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: onEdit,
                      icon: const Icon(Icons.edit_outlined),
                      label: Text(context.tr('Edit', 'বদলান')),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 112,
          child: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.receipt_long_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No transactions yet', 'এখনো লেনদেন নেই'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Record income, expenses and transfers. Your saved transactions will appear here.',
                'আয়, খরচ ও ট্রান্সফার লিখুন। সেভ করা লেনদেন এখানে দেখাবে।',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add transaction', 'লেনদেন যোগ করুন')),
            ),
          ],
        ),
      ),
    );
  }
}

class _NoResults extends StatelessWidget {
  const _NoResults({required this.onClear});
  final VoidCallback onClear;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.search_off, size: 48),
          const SizedBox(height: 12),
          Text(
            context.tr('No matching transactions', 'মিলে যাওয়া লেনদেন নেই'),
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onClear,
            child: Text(context.tr('Clear filters', 'ফিল্টার মুছুন')),
          ),
        ],
      ),
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(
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
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 20),
          OutlinedButton(
            onPressed: onRetry,
            child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
          ),
        ],
      ),
    ),
  );
}

String _typeLabel(BuildContext context, TransactionType type) =>
    context.tr(type.label, switch (type) {
      TransactionType.income => 'আয়',
      TransactionType.expense => 'খরচ',
      TransactionType.transfer => 'ট্রান্সফার',
      TransactionType.loanOut => 'দেনা-পাওনা (গেছে)',
      TransactionType.loanIn => 'দেনা-পাওনা (এসেছে)',
      TransactionType.adjustmentIn => 'ক্যাশ মিলানো (বেড়েছে)',
      TransactionType.adjustmentOut => 'ক্যাশ মিলানো (কমেছে)',
    });

/// Date with a Bangla month name in Bangla mode (Western digits stay).
String _dateLabel(BuildContext context, DateTime date) => context.tr(
  AppDates.display(date),
  '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
);
