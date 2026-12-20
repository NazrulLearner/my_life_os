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
    this.isArchived = false,
  });

  final int id;
  final String name;
  final AccountType type;
  final String currencyCode;

  /// Money in the account on day one, in minor units (QAR 12.50 -> 1250).
  final int openingBalanceMinor;

  /// Archived accounts are hidden from the active list but stay findable
  /// in the Archived section, where they can be unarchived or deleted.
  final bool isArchived;
}

/// An account together with its freshly calculated balance.
class AccountWithBalance {
  const AccountWithBalance({
    required this.account,
    required this.balanceMinor,
    this.setAsideMinor = 0,
  });

  final Account account;

  /// Opening balance + all income, expenses and transfers, in minor units.
  final int balanceMinor;

  /// Part of the balance reserved for savings goals. It is still INSIDE the
  /// balance (nothing is moved), it is only earmarked.
  final int setAsideMinor;

  /// Balance minus the money set aside. Negative means more is set aside
  /// than the account currently holds (for example after a big expense).
  int get availableMinor => balanceMinor - setAsideMinor;

  bool get isOverAllocated => availableMinor < 0 && setAsideMinor > 0;
}
