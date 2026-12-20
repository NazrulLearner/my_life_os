import 'transaction_type.dart';

/// A group for income or expenses, like "Salary" or "Food".
class Category {
  const Category({
    required this.id,
    required this.name,
    required this.kind,
    this.isArchived = false,
  });

  final int id;
  final String name;

  /// [TransactionType.income] or [TransactionType.expense].
  /// Income uses only income categories, expenses only expense categories.
  final TransactionType kind;

  /// Archived categories are hidden from pickers but stay findable in
  /// the Archived section, where they can be unarchived or deleted.
  final bool isArchived;
}
