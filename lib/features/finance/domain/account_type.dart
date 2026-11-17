import 'package:flutter/material.dart';

/// The kinds of account you can create.
///
/// To add a new kind later (for example "Savings"):
///   1. Add one line below.
///   2. Add it to [all].
/// No database change is needed.
class AccountType {
  const AccountType._(this.code, this.label, this.icon);

  /// The short name saved in the database. Never change a code after you
  /// have saved accounts with it.
  final String code;

  /// The name shown on screen.
  final String label;

  final IconData icon;

  static const AccountType cash = AccountType._(
    'cash',
    'Cash',
    Icons.payments_outlined,
  );
  static const AccountType bank = AccountType._(
    'bank',
    'Bank',
    Icons.account_balance_outlined,
  );
  static const AccountType wallet = AccountType._(
    'wallet',
    'Wallet',
    Icons.account_balance_wallet_outlined,
  );

  /// Every type offered in the form, in the order shown.
  static const List<AccountType> all = [cash, bank, wallet];

  /// Finds a type from its saved code. A code this version of the app does
  /// not know (for example from a newer version) still works and is shown
  /// with its code as the label, so the app never crashes on it.
  static AccountType fromCode(String code) {
    for (final type in all) {
      if (type.code == code) return type;
    }
    return AccountType._(code, code, Icons.help_outline);
  }

  @override
  bool operator ==(Object other) => other is AccountType && other.code == code;

  @override
  int get hashCode => code.hashCode;
}
