import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../../../core/utils/error_text.dart';
import '../../../../core/utils/money.dart';
import '../../../../routing/app_routes.dart';
import '../../domain/account.dart';
import '../providers/account_provider.dart';
import '../providers/finance_refresh.dart';
import '../widgets/finance_delete_actions.dart';
import '../widgets/account_card.dart';

/// The Finance tab: all your accounts and their total balance.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final hasAccounts = accounts.value?.isNotEmpty ?? false;

    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Accounts', 'অ্যাকাউন্ট')),
        actions: [
          IconButton(
            icon: const Icon(Icons.flag_outlined),
            tooltip: context.tr('Savings goals', 'সঞ্চয়ের লক্ষ্য'),
            onPressed: () => context.push(AppRoutes.savingsGoals),
          ),
          IconButton(
            icon: const Icon(Icons.savings_outlined),
            tooltip: context.tr('Budgets', 'বাজেট'),
            onPressed: () => context.push(AppRoutes.budgets),
          ),
          IconButton(
            icon: const Icon(Icons.receipt_long_outlined),
            tooltip: context.tr('Transactions', 'লেনদেন'),
            onPressed: () => context.push(AppRoutes.transactions),
          ),
        ],
      ),
      body: accounts.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => _ErrorState(
          message: context.tr(
            ErrorText.friendly(error, action: 'load accounts'),
            'অ্যাকাউন্ট লোড করা যায়নি। আবার চেষ্টা করুন।',
          ),
          onRetry: () => ref.invalidate(accountsProvider),
        ),
        // Archived accounts stay visible below, even with no active
        // account, so archiving never makes an account disappear.
        data: (list) => _AccountList(accounts: list),
      ),
      // With no accounts, the empty screen already has an "Add account" button.
      floatingActionButton: hasAccounts
          ? FloatingActionButton.extended(
              onPressed: () => context.push(AppRoutes.accountForm),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add account', 'অ্যাকাউন্ট যোগ করুন')),
            )
          : null,
    );
  }
}

class _AccountList extends StatelessWidget {
  const _AccountList({required this.accounts});

  final List<AccountWithBalance> accounts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final total = accounts.fold<int>(0, (sum, item) => sum + item.balanceMinor);

    return ListView(
      // Extra bottom space so the button never covers the last card.
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        if (accounts.isEmpty)
          _EmptyState(onAdd: () => context.push(AppRoutes.accountForm))
        else ...[
          Card(
            color: theme.colorScheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    context.tr('Total balance', 'মোট ব্যালেন্স'),
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    Money.format(total),
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.tr(
                      'Across ${accounts.length} '
                          '${accounts.length == 1 ? 'account' : 'accounts'} '
                          '(${AppConstants.defaultCurrency}). '
                          'Counts transactions dated up to today.',
                      '${accounts.length}টি অ্যাকাউন্ট মিলিয়ে '
                          '(${AppConstants.defaultCurrency})। '
                          'আজ পর্যন্ত তারিখের লেনদেন ধরা হয়েছে।',
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final item in accounts)
            AccountCard(
              item: item,
              onTap: () =>
                  context.push(AppRoutes.accountForm, extra: item.account),
            ),
        ],
        const _ArchivedAccountsSection(),
      ],
    );
  }
}

/// Archived accounts, with Unarchive and Delete. Archiving hides an
/// account from the total, but it is always findable here.
class _ArchivedAccountsSection extends ConsumerWidget {
  const _ArchivedAccountsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archived = ref.watch(archivedAccountsProvider);
    if (archived.hasError) {
      return ArchivedErrorRow(
        label: 'archived accounts',
        onRetry: () => ref.invalidate(archivedAccountsProvider),
      );
    }
    final list = archived.value ?? const <AccountWithBalance>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 24, 4, 4),
          child: Text(
            context.tr(
              'Archived accounts (${list.length})',
              'আর্কাইভ করা অ্যাকাউন্ট (${list.length})',
            ),
            style: theme.textTheme.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(
            context.tr(
              'Hidden from the total above. Unarchive to use one again, '
                  'or delete it permanently.',
              'উপরের মোটে ধরা হয়নি। আবার ব্যবহার করতে আর্কাইভ থেকে '
                  'ফেরান, অথবা স্থায়ীভাবে মুছে ফেলুন।',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final item in list)
          Card(
            child: ListTile(
              leading: const Icon(Icons.archive_outlined),
              title: Text(
                item.account.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                context.tr(
                  'Balance ${Money.format(item.balanceMinor)}',
                  'ব্যালেন্স ${Money.format(item.balanceMinor)}',
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.unarchive_outlined),
                    tooltip: context.tr('Unarchive', 'আর্কাইভ থেকে ফেরান'),
                    onPressed: () => _unarchive(context, ref, item.account),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: context.tr(
                      'Delete permanently',
                      'স্থায়ীভাবে মুছুন',
                    ),
                    onPressed: () =>
                        confirmAndDeleteAccount(context, ref, item.account),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _unarchive(
    BuildContext context,
    WidgetRef ref,
    Account account,
  ) async {
    try {
      await ref.read(accountRepositoryProvider).unarchive(account.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Account "${account.name}" unarchived',
              '"${account.name}" অ্যাকাউন্ট আর্কাইভ থেকে ফিরেছে',
            ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              ErrorText.friendly(error, action: 'unarchive the account'),
              'অ্যাকাউন্টটি আর্কাইভ থেকে ফেরানো যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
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
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.account_balance_wallet_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              context.tr('No accounts yet', 'এখনো অ্যাকাউন্ট নেই'),
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Add the places where your money lives, like your cash, '
                    'your bank account or a wallet.',
                'যেখানে আপনার টাকা থাকে সেগুলো যোগ করুন, যেমন নগদ টাকা, '
                    'ব্যাংক অ্যাকাউন্ট বা ওয়ালেট।',
              ),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add account', 'অ্যাকাউন্ট যোগ করুন')),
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
    final theme = Theme.of(context);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 24),
            OutlinedButton(
              onPressed: onRetry,
              child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
            ),
          ],
        ),
      ),
    );
  }
}
