import 'package:flutter/material.dart';

import '../../../../../core/utils/money.dart';
import '../../../domain/account.dart';
import '../../../domain/transaction_type.dart';

/// The big card at the top: total balance, what is free to spend, and the
/// quick buttons to add money in or out.
class BalanceCard extends StatelessWidget {
  const BalanceCard({
    super.key,
    required this.accounts,
    required this.onOpenAccounts,
    required this.onAddAccount,
    required this.onQuickAdd,
  });

  final List<AccountWithBalance> accounts;
  final VoidCallback onOpenAccounts;
  final VoidCallback onAddAccount;
  final ValueChanged<TransactionType> onQuickAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final on = scheme.onPrimary;

    final total = accounts.fold<int>(0, (sum, a) => sum + a.balanceMinor);
    final setAside = accounts.fold<int>(0, (sum, a) => sum + a.setAsideMinor);
    final available = total - setAside;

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
                  'Total balance',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: on.withValues(alpha: 0.9),
                  ),
                ),
              ),
              if (accounts.isNotEmpty)
                TextButton(
                  onPressed: onOpenAccounts,
                  style: TextButton.styleFrom(
                    foregroundColor: on,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${accounts.length} ${accounts.length == 1 ? 'account' : 'accounts'}',
                      ),
                      const Icon(Icons.chevron_right, size: 18),
                    ],
                  ),
                ),
            ],
          ),
          if (accounts.isEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Add your first account to start tracking your money.',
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
              label: const Text('Add account'),
            ),
          ] else ...[
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                Money.format(total),
                style: theme.textTheme.headlineMedium?.copyWith(
                  color: on,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _Pill(
                  label: 'Available',
                  value: Money.format(available),
                  color: on,
                ),
                if (setAside > 0)
                  _Pill(
                    label: 'Set aside for savings',
                    value: Money.format(setAside),
                    color: on,
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: _QuickButton(
                    icon: Icons.arrow_downward,
                    label: 'Income',
                    onPressed: () => onQuickAdd(TransactionType.income),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickButton(
                    icon: Icons.arrow_upward,
                    label: 'Expense',
                    onPressed: () => onQuickAdd(TransactionType.expense),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _QuickButton(
                    icon: Icons.swap_horiz,
                    label: 'Transfer',
                    onPressed: () => onQuickAdd(TransactionType.transfer),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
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

class _QuickButton extends StatelessWidget {
  const _QuickButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final on = Theme.of(context).colorScheme.onPrimary;
    return FilledButton.icon(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: on.withValues(alpha: 0.18),
        foregroundColor: on,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 8),
      ),
      icon: Icon(icon, size: 18),
      label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
    );
  }
}
