import '../../../core/utils/app_dates.dart';
import 'transaction_type.dart';

/// One saved money movement, ready to show and edit in the Finance screens.
class FinanceTransaction {
  const FinanceTransaction({
    required this.id,
    required this.type,
    required this.amountMinor,
    required this.occurredOn,
    required this.accountId,
    required this.accountName,
    required this.categoryId,
    this.toAccountId,
    this.toAccountName,
    this.categoryName,
    this.note,
    this.loanId,
  });

  final int id;
  final TransactionType type;
  final int amountMinor;
  final DateTime occurredOn;
  final int accountId;
  final String accountName;
  final int? toAccountId;
  final String? toAccountName;
  final int? categoryId;
  final String? categoryName;
  final String? note;

  /// Set when this is a Dena-Paona movement: the loan it belongs to,
  /// so tapping it opens the loan instead of the transaction form.
  final int? loanId;

  bool get isFuture =>
      AppDates.toDb(occurredOn).compareTo(AppDates.today()) > 0;
}
