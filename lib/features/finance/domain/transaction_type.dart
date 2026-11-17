import 'package:flutter/material.dart';

/// The three kinds of money movement.
///
/// Unlike account types, these three are fixed: the database itself only
/// allows these exact codes.
enum TransactionType {
  income('income', 'Income', Icons.arrow_downward),
  expense('expense', 'Expense', Icons.arrow_upward),
  transfer('transfer', 'Transfer', Icons.swap_horiz);

  const TransactionType(this.code, this.label, this.icon);

  /// The short name saved in the database.
  final String code;

  /// The name shown on screen.
  final String label;

  final IconData icon;

  /// Income and expense need a category. A transfer must not have one.
  bool get hasCategory => this != TransactionType.transfer;

  static TransactionType fromCode(String code) {
    return TransactionType.values.firstWhere((type) => type.code == code);
  }
}
