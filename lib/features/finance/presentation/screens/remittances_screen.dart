import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../data/remittance_repository.dart';
import '../../domain/remittance.dart';
import '../../domain/remittance_math.dart';
import '../providers/finance_refresh.dart';
import '../providers/remittance_provider.dart';

/// Money sent home: totals at the top, then every remittance.
///
/// Each remittance is linked to one expense transaction, so deleting one
/// here also deletes that expense and the money returns to the account
/// balance. The confirmation says so before anything is deleted.
class RemittancesScreen extends ConsumerWidget {
  const RemittancesScreen({super.key});

  Future<void> _openForm(
    BuildContext context,
    WidgetRef ref, [
    Remittance? item,
  ]) async {
    await context.push(AppRoutes.remittanceForm, extra: item);
    if (context.mounted) refreshAllFinanceData(ref);
  }

  Future<void> _toggleStatus(
    BuildContext context,
    WidgetRef ref,
    Remittance item,
  ) async {
    final next = item.isReceived
        ? RemittanceStatus.sent
        : RemittanceStatus.received;
    try {
      await ref.read(remittanceRepositoryProvider).setStatus(item.id, next);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            next == RemittanceStatus.received
                ? 'Marked as received'
                : 'Marked as sent (not received yet)',
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      final message = error is InvalidRemittanceException
          ? error.message
          : ErrorText.friendly(error, action: 'update the remittance');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Remittance item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Delete remittance to ${item.receiverName}?'),
        content: Text(
          'This permanently deletes the remittance of '
          '${Money.format(item.amountSentMinor)} sent on '
          '${AppDates.display(AppDates.fromDb(item.sentOn))}, and its '
          'expense transaction of ${Money.format(item.totalOutMinor)} '
          '(sent + fee). The money will come back into the '
          '${item.accountName} balance. This cannot be undone. '
          'Tip: export a backup first (Settings > Backup).',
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
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(remittanceRepositoryProvider).delete(item.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Remittance deleted')));
    } catch (error) {
      if (!context.mounted) return;
      final message = error is InvalidRemittanceException
          ? error.message
          : ErrorText.friendly(error, action: 'delete the remittance');
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remittances = ref.watch(remittancesProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Remittances')),
      body: remittances.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: ErrorText.friendly(error, action: 'load remittances'),
          onRetry: () => ref.invalidate(remittancesProvider),
        ),
        data: (items) {
          if (items.isEmpty) {
            return _EmptyState(onAdd: () => _openForm(context, ref));
          }
          final summary = RemittanceSummary.from(items, AppDates.today());
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              _SummaryCard(summary: summary),
              const SizedBox(height: 12),
              for (final item in items) ...[
                _RemittanceTile(
                  item: item,
                  onTap: () => _openForm(context, ref, item),
                  onToggleStatus: () => _toggleStatus(context, ref, item),
                  onDelete: () => _confirmDelete(context, ref, item),
                ),
                const SizedBox(height: 8),
              ],
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add remittance'),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.summary});

  final RemittanceSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget line(String label, String value) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 12),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  value,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sent home',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            line('This month sent', Money.format(summary.thisMonthSentMinor)),
            line('This year sent', Money.format(summary.thisYearSentMinor)),
            line(
              'Total received at home',
              Money.format(summary.totalReceivedMinor, currency: 'BDT'),
            ),
            const SizedBox(height: 4),
            Text(
              'Sent totals do not include fees.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemittanceTile extends StatelessWidget {
  const _RemittanceTile({
    required this.item,
    required this.onTap,
    required this.onToggleStatus,
    required this.onDelete,
  });

  final Remittance item;
  final VoidCallback onTap;
  final VoidCallback onToggleStatus;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final feeText = item.feeMinor > 0
        ? ' + fee ${Money.format(item.feeMinor)}'
        : '';
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: item.isReceived
              ? theme.colorScheme.primaryContainer
              : theme.colorScheme.secondaryContainer,
          foregroundColor: item.isReceived
              ? theme.colorScheme.onPrimaryContainer
              : theme.colorScheme.onSecondaryContainer,
          child: Icon(
            item.isReceived ? Icons.check : Icons.schedule_outlined,
            size: 20,
          ),
        ),
        title: Text(
          item.receiverName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${AppDates.display(AppDates.fromDb(item.sentOn))} · '
          '${item.method.label} · from ${item.accountName}\n'
          'Sent ${Money.format(item.amountSentMinor)}$feeText · '
          'rate ${RemittanceMath.rateToPlainText(item.exchangeRateMicro)}\n'
          '${item.isReceived ? 'Received' : 'Not received yet'}'
          '${item.receivedOn == null ? '' : ' on ${AppDates.display(AppDates.fromDb(item.receivedOn!))}'}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        isThreeLine: true,
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              Money.format(item.amountReceivedMinor, currency: 'BDT'),
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            PopupMenuButton<String>(
              tooltip: 'Remittance actions',
              onSelected: (action) {
                switch (action) {
                  case 'edit':
                    onTap();
                  case 'toggle':
                    onToggleStatus();
                  case 'delete':
                    onDelete();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(
                    item.isReceived ? 'Mark as sent' : 'Mark as received',
                  ),
                ),
                const PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.send_outlined,
              size: 56,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              'No remittances yet',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'When you send money home, record it here. The amount '
              'leaves your account as one expense, and you can see how '
              'much arrived and at what rate.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: const Text('Add remittance'),
            ),
          ],
        ),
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
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}
