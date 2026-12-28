import 'package:flutter/material.dart';

import '../../../../core/utils/money.dart';
import '../../domain/dashboard_stats.dart';
import '../../../../core/i18n/language_scope.dart';

/// The big card at the top of Home: total balance per currency (never
/// mixed together). The per-account breakdown is folded away behind
/// one tap so the big number is what the eye lands on.
class BalanceHeroCard extends StatelessWidget {
  const BalanceHeroCard({
    super.key,
    required this.balances,
    required this.onOpenAccounts,
    required this.onAddAccount,
  });

  /// One row per currency, QAR first (see DashboardStats).
  final List<CurrencyBalance> balances;
  final VoidCallback onOpenAccounts;
  final VoidCallback onAddAccount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final on = scheme.onPrimary;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, scheme.tertiary, 0.45)!,
          ],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined, color: on, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.tr('Total balance', 'মোট ব্যালান্স'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: on.withValues(alpha: 0.9),
                  ),
                ),
              ),
              if (balances.isNotEmpty)
                TextButton(
                  onPressed: onOpenAccounts,
                  style: TextButton.styleFrom(
                    foregroundColor: on,
                    minimumSize: const Size(48, 48),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(context.tr('Accounts', 'অ্যাকাউন্ট')),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ),
            ],
          ),
          if (balances.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              context.tr(
                'Add your first account to start tracking your money.',
                'টাকার হিসাব শুরু করতে প্রথম অ্যাকাউন্ট যোগ করুন।',
              ),
              style: theme.textTheme.bodyMedium?.copyWith(color: on),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: onAddAccount,
              style: FilledButton.styleFrom(
                backgroundColor: on,
                foregroundColor: scheme.primary,
              ),
              icon: const Icon(Icons.add),
              label: Text(context.tr('Add account', 'অ্যাকাউন্ট যোগ করুন')),
            ),
          ] else ...[
            for (var i = 0; i < balances.length; i++) ...[
              if (i > 0) Divider(color: on.withValues(alpha: 0.25), height: 28),
              _CurrencyBlock(balance: balances[i], isPrimary: i == 0),
            ],
          ],
        ],
      ),
    );
  }
}

class _CurrencyBlock extends StatefulWidget {
  const _CurrencyBlock({required this.balance, required this.isPrimary});

  final CurrencyBalance balance;
  final bool isPrimary;

  @override
  State<_CurrencyBlock> createState() => _CurrencyBlockState();
}

class _CurrencyBlockState extends State<_CurrencyBlock> {
  static const int _maxAccountRows = 4;

  // One account needs no folding; several start folded.
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = theme.colorScheme.onPrimary;
    final balance = widget.balance;
    final isPrimary = widget.isPrimary;
    final accounts = balance.accounts;
    final showAccounts = accounts.length <= 1 || _expanded;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            Money.format(balance.totalMinor, currency: balance.currency),
            style:
                (isPrimary
                        ? theme.textTheme.displaySmall
                        : theme.textTheme.headlineMedium)
                    ?.copyWith(color: on, fontWeight: FontWeight.w800),
          ),
        ),
        if (balance.setAsideMinor > 0) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _Pill(
                label: context.tr('Available', 'ব্যবহারযোগ্য'),
                value: Money.format(
                  balance.availableMinor,
                  currency: balance.currency,
                ),
                color: on,
              ),
              _Pill(
                label: context.tr('Set aside', 'আলাদা রাখা'),
                value: Money.format(
                  balance.setAsideMinor,
                  currency: balance.currency,
                ),
                color: on,
              ),
            ],
          ),
        ],
        const SizedBox(height: 4),
        if (accounts.length > 1)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => _expanded = !_expanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 18,
                    color: on.withValues(alpha: 0.9),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${accounts.length} accounts',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: on,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    _expanded
                        ? Icons.keyboard_arrow_up
                        : Icons.keyboard_arrow_down,
                    color: on,
                  ),
                ],
              ),
            ),
          ),
        if (showAccounts) ...[
          for (final item in accounts.take(_maxAccountRows))
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Icon(
                    item.account.type.icon,
                    size: 16,
                    color: on.withValues(alpha: 0.85),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: on.withValues(alpha: 0.92),
                      ),
                    ),
                  ),
                  Text(
                    Money.format(item.balanceMinor, currency: balance.currency),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: on,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          if (accounts.length > _maxAccountRows)
            Text(
              '+ ${accounts.length - _maxAccountRows} more accounts',
              style: theme.textTheme.bodySmall?.copyWith(
                color: on.withValues(alpha: 0.85),
              ),
            ),
        ],
      ],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label  ',
              style: TextStyle(color: color.withValues(alpha: 0.85)),
            ),
            TextSpan(
              text: value,
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}
