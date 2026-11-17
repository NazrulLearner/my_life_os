import 'account_type.dart';

/// One place where your money lives (a cash wallet, a bank account, ...).
///
/// Note: the current balance is NOT part of this class. It is always
/// calculated from the opening balance plus transactions
/// (see [AccountWithBalance]).
class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.currencyCode,
    required this.openingBalanceMinor,
  });

  final int id;
  final String name;
  final AccountType type;
  final String currencyCode;

  /// Money in the account on day one, in minor units (QAR 12.50 -> 1250).
  final int openingBalanceMinor;
}

/// An account together with its freshly calculated balance.
class AccountWithBalance {
  const AccountWithBalance({required this.account, required this.balanceMinor});

  final Account account;

  /// Opening balance + all income, expenses and transfers, in minor units.
  final int balanceMinor;
}
