import 'transaction_type.dart';

/// Cash milano: counting the real cash and comparing it with the
/// app balance, account by account.
///
/// Accounting: the counted amount is a snapshot of reality. The
/// difference is always counted - app balance. The person then
/// chooses:
///   - record only: the count is saved, the balance does not move;
///   - adjust: exactly ONE adjustment transaction of
///     abs(difference) corrects the balance to the counted amount
///     (adjustment_in when counted was more, adjustment_out when
///     less), with a reason, so the correction is never silent.
/// Adjustment movements are not income or expense, so reports,
/// budgets and category totals never count them. Deleting a
/// reconciliation deletes its adjustment transaction with it,
/// reversing the balance exactly.
///
/// The snapshot numbers (counted, app balance, difference) are
/// stored because they describe that day; they cannot be
/// recalculated later. The database CHECK keeps
/// difference = counted - app balance, so they cannot disagree.

/// One saved cash count, ready to show in the history.
class CashReconciliation {
  const CashReconciliation({
    required this.id,
    required this.accountId,
    required this.accountName,
    required this.currencyCode,
    required this.countedMinor,
    required this.appBalanceMinor,
    required this.differenceMinor,
    required this.adjusted,
    required this.reconciledOn,
    this.transactionId,
    this.reason,
  });

  final int id;
  final int accountId;
  final String accountName;

  /// Follows the account. Counts of different currencies are never
  /// added together.
  final String currencyCode;

  /// What was actually counted, in minor units (>= 0).
  final int countedMinor;

  /// What the app said the balance was that day (may be negative).
  final int appBalanceMinor;

  /// counted - app balance. Positive: more cash than the app said.
  final int differenceMinor;

  /// True when the balance was corrected to the counted amount.
  final bool adjusted;

  /// The adjustment transaction, when [adjusted].
  final int? transactionId;

  /// Why the difference happened. Required when [adjusted];
  /// an optional note when record-only.
  final String? reason;

  /// 'YYYY-MM-DD' the cash was counted.
  final String reconciledOn;

  bool get matched => differenceMinor == 0;

  /// How much this record moved the account balance: the
  /// difference when adjusted, zero when record-only. Deleting
  /// the record moves the balance back by exactly this amount.
  int get balanceEffectMinor => adjusted ? differenceMinor : 0;
}

/// What the person chose to do with a difference.
enum ReconciliationChoice {
  /// Save the count only; the balance stays as the app says.
  recordOnly,

  /// Correct the balance to the counted amount (needs a reason).
  adjust,
}

/// The checked result of planning one cash count: everything the
/// repository must write, decided by pure logic so it can be
/// tested without a database.
class ReconciliationPlan {
  const ReconciliationPlan._({
    required this.countedMinor,
    required this.appBalanceMinor,
    required this.differenceMinor,
    required this.adjusted,
    required this.reason,
  });

  final int countedMinor;
  final int appBalanceMinor;
  final int differenceMinor;

  /// True only when an adjustment transaction must be written:
  /// the person chose adjust AND there is a difference. Adjusting
  /// a count that already matches is simply a record of a match.
  final bool adjusted;

  /// Cleaned reason/note, or null. Always present when [adjusted].
  final String? reason;

  /// The adjustment movement to write, or null when record-only.
  TransactionType? get adjustmentType => !adjusted
      ? null
      : differenceMinor > 0
      ? TransactionType.adjustmentIn
      : TransactionType.adjustmentOut;

  /// The adjustment amount (always above zero when [adjusted]).
  int get adjustmentAmountMinor => differenceMinor.abs();

  /// The balance right after this plan is saved: the counted
  /// amount when adjusted, the unchanged app balance otherwise.
  int get balanceAfterMinor => adjusted ? countedMinor : appBalanceMinor;

  /// Plans one count. Throws [ArgumentError] with a plain-words
  /// message when the count cannot be saved: a negative counted
  /// amount, or an adjustment without a reason.
  static ReconciliationPlan plan({
    required int countedMinor,
    required int appBalanceMinor,
    required ReconciliationChoice choice,
    String? reason,
  }) {
    if (countedMinor < 0) {
      throw ArgumentError('The counted amount cannot be negative.');
    }
    final difference = countedMinor - appBalanceMinor;
    final adjusted = choice == ReconciliationChoice.adjust && difference != 0;
    final cleanReason = reason?.trim();
    if (adjusted && (cleanReason == null || cleanReason.isEmpty)) {
      throw ArgumentError(
        'Please write the reason for the difference. '
        'An adjustment without a reason is never saved.',
      );
    }
    return ReconciliationPlan._(
      countedMinor: countedMinor,
      appBalanceMinor: appBalanceMinor,
      differenceMinor: difference,
      adjusted: adjusted,
      reason: (cleanReason == null || cleanReason.isEmpty) ? null : cleanReason,
    );
  }
}

/// The balance after deleting [record] from an account whose
/// balance is [currentBalanceMinor]: an adjusted record reverses
/// by exactly its difference, a record-only one changes nothing.
int balanceAfterDeletingReconciliation(
  int currentBalanceMinor,
  CashReconciliation record,
) => currentBalanceMinor - record.balanceEffectMinor;

/// One account on the Cash milano screen: its current derived
/// balance plus when it was last counted.
class CashMilanoAccount {
  const CashMilanoAccount({
    required this.accountId,
    required this.accountName,
    required this.currencyCode,
    required this.balanceMinor,
    this.lastReconciledOn,
    this.lastDifferenceMinor,
    this.lastAdjusted,
  });

  final int accountId;
  final String accountName;
  final String currencyCode;

  /// Current derived balance (today or earlier transactions only).
  final int balanceMinor;

  /// 'YYYY-MM-DD' of the latest count, or null when never counted.
  final String? lastReconciledOn;

  /// Difference of the latest count, when there is one.
  final int? lastDifferenceMinor;

  /// Whether the latest count adjusted the balance.
  final bool? lastAdjusted;

  bool get neverCounted => lastReconciledOn == null;
}
