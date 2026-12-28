import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/utils/app_dates.dart';
import '../../../../core/i18n/language_scope.dart';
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
                ? context.tr(
                    'Marked as received',
                    'পেয়েছে বলে চিহ্ন দেওয়া হয়েছে',
                  )
                : context.tr(
                    'Marked as sent (not received yet)',
                    'পাঠানো হয়েছে বলে চিহ্ন দেওয়া হয়েছে (এখনো পায়নি)',
                  ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      final message = context.tr(
        error is InvalidRemittanceException
            ? error.message
            : ErrorText.friendly(error, action: 'update the remittance'),
        'রেমিট্যান্সটি বদলানো যায়নি। আবার চেষ্টা করুন।',
      );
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
        title: Text(
          dialogContext.tr(
            'Delete remittance to ${item.receiverName}?',
            '${item.receiverName}-কে পাঠানো রেমিট্যান্স মুছবেন?',
          ),
        ),
        content: Text(
          dialogContext.tr(
            'This permanently deletes the remittance of '
                '${Money.format(item.amountSentMinor)} sent on '
                '${AppDates.display(AppDates.fromDb(item.sentOn))}, and its '
                'expense transaction of ${Money.format(item.totalOutMinor)} '
                '(sent + fee). The money will come back into the '
                '${item.accountName} balance. If this remittance '
                'was added to Barir hishab, that home entry is '
                'removed too. This cannot be undone. '
                'Tip: export a backup first (Settings > Backup).',
            'এতে ${_dateLabel(dialogContext, AppDates.fromDb(item.sentOn))} '
                'তারিখে পাঠানো ${Money.format(item.amountSentMinor)}-এর '
                'রেমিট্যান্স এবং তার ${Money.format(item.totalOutMinor)} '
                '(পাঠানো + ফি) খরচের লেনদেন স্থায়ীভাবে মুছে যাবে। টাকাটা '
                '${item.accountName} ব্যালেন্সে ফিরে আসবে। এই রেমিট্যান্স '
                'বাড়ির হিসাবে যোগ করা থাকলে সেই এন্ট্রিও মুছে যাবে। '
                'এটা আর ফেরানো যাবে না। পরামর্শ: আগে ব্যাকআপ নিন '
                '(সেটিংস > ব্যাকআপ)।',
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
    if (confirmed != true || !context.mounted) return;
    try {
      await ref.read(remittanceRepositoryProvider).delete(item.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Remittance deleted', 'রেমিট্যান্স মুছে গেছে'),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      final message = context.tr(
        error is InvalidRemittanceException
            ? error.message
            : ErrorText.friendly(error, action: 'delete the remittance'),
        'রেমিট্যান্সটি মোছা যায়নি। আবার চেষ্টা করুন।',
      );
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final remittances = ref.watch(remittancesProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Remittances', 'রেমিট্যান্স'))),
      body: remittances.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load remittances'),
            'রেমিট্যান্স লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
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
        label: Text(context.tr('Add remittance', 'রেমিট্যান্স যোগ করুন')),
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
              context.tr('Sent home', 'বাড়িতে পাঠানো'),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            line(
              context.tr('This month sent', 'এই মাসে পাঠানো'),
              Money.format(summary.thisMonthSentMinor),
            ),
            line(
              context.tr('This year sent', 'এই বছরে পাঠানো'),
              Money.format(summary.thisYearSentMinor),
            ),
            line(
              context.tr('Total received at home', 'বাড়িতে মোট পেয়েছে'),
              Money.format(summary.totalReceivedMinor, currency: 'BDT'),
            ),
            const SizedBox(height: 4),
            Text(
              context.tr(
                'Sent totals do not include fees.',
                'পাঠানোর মোটে ফি ধরা হয়নি।',
              ),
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
        ? context.tr(
            ' + fee ${Money.format(item.feeMinor)}',
            ' + ফি ${Money.format(item.feeMinor)}',
          )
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
          context.tr(
            '${AppDates.display(AppDates.fromDb(item.sentOn))} · '
                '${item.method.label} · from ${item.accountName}\n'
                'Sent ${Money.format(item.amountSentMinor)}$feeText · '
                'rate ${RemittanceMath.rateToPlainText(item.exchangeRateMicro)}\n'
                '${item.isReceived ? 'Received' : 'Not received yet'}'
                '${item.receivedOn == null ? '' : ' on ${AppDates.display(AppDates.fromDb(item.receivedOn!))}'}',
            '${_dateLabel(context, AppDates.fromDb(item.sentOn))} · '
                '${_methodLabel(context, item.method)} · ${item.accountName} থেকে\n'
                'পাঠানো ${Money.format(item.amountSentMinor)}$feeText · '
                'রেট ${RemittanceMath.rateToPlainText(item.exchangeRateMicro)}\n'
                '${item.isReceived ? 'পেয়েছে' : 'এখনো পায়নি'}'
                '${item.receivedOn == null ? '' : ' ${_dateLabel(context, AppDates.fromDb(item.receivedOn!))} তারিখে'}',
          ),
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
              tooltip: context.tr('Remittance actions', 'রেমিট্যান্সের কাজ'),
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
                PopupMenuItem(
                  value: 'edit',
                  child: Text(context.tr('Edit', 'বদলান')),
                ),
                PopupMenuItem(
                  value: 'toggle',
                  child: Text(
                    item.isReceived
                        ? context.tr(
                            'Mark as sent',
                            'পাঠানো হয়েছে বলে চিহ্ন দিন',
                          )
                        : context.tr(
                            'Mark as received',
                            'পেয়েছে বলে চিহ্ন দিন',
                          ),
                  ),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(context.tr('Delete', 'মুছুন')),
                ),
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
              context.tr('No remittances yet', 'এখনো রেমিট্যান্স নেই'),
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'When you send money home, record it here. The amount '
                    'leaves your account as one expense, and you can see how '
                    'much arrived and at what rate.',
                'বাড়িতে টাকা পাঠালে এখানে লিখুন। পরিমাণটা একটি খরচ হিসেবে '
                    'আপনার অ্যাকাউন্ট থেকে যাবে, আর কত পৌঁছেছে ও কোন রেটে '
                    'তা দেখতে পাবেন।',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add remittance', 'রেমিট্যান্স যোগ করুন')),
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

String _methodLabel(BuildContext context, RemittanceMethod method) =>
    context.tr(method.label, switch (method) {
      RemittanceMethod.bank => 'ব্যাংক',
      RemittanceMethod.mobileBanking => 'মোবাইল ব্যাংকিং',
      RemittanceMethod.exchangeHouse => 'এক্সচেঞ্জ হাউস',
      RemittanceMethod.cash => 'নগদ / হাতে',
      RemittanceMethod.other => 'অন্য',
    });

/// Date with a Bangla month name in Bangla mode (Western digits stay).
String _dateLabel(BuildContext context, DateTime date) => context.tr(
  AppDates.display(date),
  '${date.day} ${const ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'][date.month - 1]} ${date.year}',
);
