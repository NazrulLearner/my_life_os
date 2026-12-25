import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/finance_colors.dart';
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
        onEdit: () => Navigator.pop(sheetContext, 'edit'),
        onDelete: () => Navigator.pop(sheetContext, 'delete'),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'edit') {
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
        title: const Text('Delete transaction?'),
        content: Text(
          'This will permanently delete the ${item.type.label.toLowerCase()} '
          'of ${Money.format(item.amountMinor)}. Account balances will be recalculated.',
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
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(transactionRepositoryProvider).delete(item.id);
      ref.invalidate(transactionsProvider);
      ref.invalidate(accountsProvider);
      ref.invalidate(monthlyReportProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Transaction deleted')));
    } on InvalidTransactionException catch (error) {
      _showError(error.message);
    } catch (error) {
      _showError(ErrorText.friendly(error, action: 'delete the transaction'));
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
      appBar: AppBar(title: const Text('Transaction history')),
      body: transactions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: ErrorText.friendly(error, action: 'load transactions'),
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
        label: const Text('Add transaction'),
      ),
    );
  }

  Widget _buildFilters(BuildContext context) {
    final theme = Theme.of(context);
    final range = _activeDateRange;
    final dateLabel = switch (_datePreset) {
      _DatePreset.all => 'All dates',
      _DatePreset.today => 'Today',
      _DatePreset.week => 'This week',
      _DatePreset.month => 'This month',
      _DatePreset.custom =>
        range == null
            ? 'Choose dates'
            : '${AppDates.display(range.start)} – ${AppDates.display(range.end)}',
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
                hintText: 'Search note, category or account',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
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
                    'All',
                    _typeFilter == null,
                    () => setState(() => _typeFilter = null),
                  ),
                  for (final type in TransactionType.values)
                    _filterChip(
                      type.label,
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
                      items: const [
                        DropdownMenuItem(
                          value: _DatePreset.all,
                          child: Text('All dates'),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.today,
                          child: Text('Today'),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.week,
                          child: Text('This week'),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.month,
                          child: Text('This month'),
                        ),
                        DropdownMenuItem(
                          value: _DatePreset.custom,
                          child: Text('Custom range'),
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
    final sign = isIncome
        ? '+'
        : isExpense
        ? '-'
        : '';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Transaction details', style: theme.textTheme.titleLarge),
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
            _detailRow('Type', item.type.label),
            if (item.categoryName != null)
              _detailRow('Category', item.categoryName!),
            _detailRow('Date', AppDates.display(item.occurredOn)),
            _detailRow('From / Account', item.accountName),
            if (item.toAccountName != null)
              _detailRow('To account', item.toAccountName!),
            if (item.note != null && item.note!.isNotEmpty)
              _detailRow('Note', item.note!),
            if (item.isFuture)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Upcoming — not yet counted in account balances.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.upcoming,
                  ),
                ),
              ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Edit'),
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
            Text('No transactions yet', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            const Text(
              'Record income, expenses and transfers. Your saved transactions will appear here.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add transaction'),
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
          const Text('No matching transactions'),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onClear,
            child: const Text('Clear filters'),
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
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    ),
  );
}
