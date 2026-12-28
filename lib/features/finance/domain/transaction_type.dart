import 'package:flutter/material.dart';

/// The kinds of money movement.
///
/// Unlike account types, these are fixed: the database itself only
/// allows these exact codes.
///
/// [loanOut] / [loanIn] are Dena-Paona movements (money lent or
/// repaid, money borrowed or received back). They move the account
/// balance exactly like expense/income, but they are NOT expense or
/// income: lending is not spending and a repayment is not earning,
/// so reports, budgets and category totals must never count them.
/// They are created only by the Dena-Paona screens, never by the
/// transaction form, and they have no category.
enum TransactionType {
  income('income', 'Income', Icons.arrow_downward),
  expense('expense', 'Expense', Icons.arrow_upward),
  transfer('transfer', 'Transfer', Icons.swap_horiz),
  loanOut('loan_out', 'Loan out', Icons.north_east),
  loanIn('loan_in', 'Loan in', Icons.south_west);

  const TransactionType(this.code, this.label, this.icon);

  /// The short name saved in the database.
  final String code;

  /// The name shown on screen.
  final String label;

  final IconData icon;

  /// Income and expense need a category. A transfer and a loan
  /// movement must not have one.
  bool get hasCategory =>
      this == TransactionType.income || this == TransactionType.expense;

  /// True for Dena-Paona movements, which belong to a loan or a loan
  /// payment and are edited only from Finance > Dena-Paona.
  bool get isLoan =>
      this == TransactionType.loanOut || this == TransactionType.loanIn;

  /// The types the transaction form may create.
  static const List<TransactionType> formTypes = [
    TransactionType.income,
    TransactionType.expense,
    TransactionType.transfer,
  ];

  static TransactionType fromCode(String code) {
    return TransactionType.values.firstWhere((type) => type.code == code);
  }
}
