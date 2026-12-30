import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/cash_reconciliation.dart';
import 'account_repository.dart';

/// A Cash milano change that is not allowed. [message] is safe to show.
class InvalidCashReconciliationException implements Exception {
  const InvalidCashReconciliationException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes cash reconciliations.
///
/// Accounting: the app balance is read INSIDE the same database
/// transaction that writes the count (and its adjustment), so the
/// snapshot, the difference and the balance can never disagree,
/// and two quick saves cannot both adjust the same difference:
/// the second save re-reads the corrected balance, sees a zero
/// difference, and records a match instead of adjusting again.
/// Record-only writes no transaction, so the balance cannot move.
/// Delete removes the record and its adjustment transaction in
/// one transaction, reversing the balance exactly.
class CashReconciliationRepository {
  CashReconciliationRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// Active accounts with their current derived balances and last
  /// count info, for the account selection list.
  Future<List<CashMilanoAccount>> getAccounts() async {
    final accounts = await AccountRepository(_appDatabase)
        .getActiveAccountsWithBalance();
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT r.account_id, r.reconciled_on, r.difference_minor, r.adjusted
FROM cash_reconciliations r
WHERE r.id = (
  SELECT r2.id FROM cash_reconciliations r2
  WHERE r2.account_id = r.account_id
  ORDER BY r2.reconciled_on DESC, r2.id DESC
  LIMIT 1
)
''');
    final lastByAccount = {
      for (final row in rows) row['account_id'] as int: row,
    };
    return [
      for (final item in accounts)
        CashMilanoAccount(
          accountId: item.account.id,
          accountName: item.account.name,
          currencyCode: item.account.currencyCode,
          balanceMinor: item.balanceMinor,
          lastReconciledOn:
              lastByAccount[item.account.id]?['reconciled_on'] as String?,
          lastDifferenceMinor:
              (lastByAccount[item.account.id]?['difference_minor'] as num?)
                  ?.toInt(),
          lastAdjusted: switch (lastByAccount[item.account.id]?['adjusted']) {
            1 => true,
            0 => false,
            _ => null,
          },
        ),
    ];
  }

  /// Count history, newest first. One account when [accountId] is
  /// given, every account otherwise.
  Future<List<CashReconciliation>> getHistory({int? accountId}) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT r.id, r.account_id, r.counted_minor, r.app_balance_minor,
       r.difference_minor, r.adjusted, r.transaction_id, r.reason,
       r.reconciled_on, a.name AS account_name, a.currency_code
FROM cash_reconciliations r
JOIN accounts a ON a.id = r.account_id
${accountId == null ? '' : 'WHERE r.account_id = ?'}
ORDER BY r.reconciled_on DESC, r.id DESC
''', accountId == null ? null : [accountId]);
    return rows.map(_fromRow).toList();
  }

  CashReconciliation _fromRow(Map<String, Object?> row) {
    return CashReconciliation(
      id: row['id'] as int,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      currencyCode: row['currency_code'] as String,
      countedMinor: row['counted_minor'] as int,
      appBalanceMinor: row['app_balance_minor'] as int,
      differenceMinor: row['difference_minor'] as int,
      adjusted: row['adjusted'] == 1,
      transactionId: row['transaction_id'] as int?,
      reason: row['reason'] as String?,
      reconciledOn: row['reconciled_on'] as String,
    );
  }

  /// Saves one cash count and returns what was decided.
  ///
  /// [reconciledOn] is 'YYYY-MM-DD', today when omitted. A past
  /// date is allowed (the count was written down late): the app
  /// balance is then the balance AS OF that date and the
  /// adjustment is dated that day, so later transactions still
  /// apply on top. A future date is refused: cash cannot be
  /// counted tomorrow, and future-dated transactions are not in
  /// today's balance yet.
  Future<ReconciliationPlan> add({
    required int accountId,
    required int countedMinor,
    required ReconciliationChoice choice,
    String? reason,
    String? reconciledOn,
  }) async {
    final date = reconciledOn ?? AppDates.today();
    if (!AppDates.isValidDbDate(date)) {
      throw const InvalidCashReconciliationException(
        'Please choose a valid count date.',
      );
    }
    if (date.compareTo(AppDates.today()) > 0) {
      throw const InvalidCashReconciliationException(
        'The count date cannot be in the future.',
      );
    }
    if (countedMinor < 0) {
      throw const InvalidCashReconciliationException(
        'The counted amount cannot be negative.',
      );
    }
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final accountRows = await txn.query(
        'accounts',
        columns: ['name', 'is_archived'],
        where: 'id = ?',
        whereArgs: [accountId],
      );
      if (accountRows.isEmpty) {
        throw const InvalidCashReconciliationException(
          'The chosen account no longer exists. Please choose another one.',
        );
      }
      if (accountRows.first['is_archived'] == 1) {
        throw const InvalidCashReconciliationException(
          'The chosen account is archived. Please choose an active account.',
        );
      }
      // The derived balance as of the count date, read inside this
      // transaction: nothing can change between reading it and
      // writing the adjustment.
      final balance = await AccountRepository.readBalance(txn, accountId, date);
      if (balance == null) {
        throw const InvalidCashReconciliationException(
          'The chosen account no longer exists. Please choose another one.',
        );
      }
      final ReconciliationPlan plan;
      try {
        plan = ReconciliationPlan.plan(
          countedMinor: countedMinor,
          appBalanceMinor: balance.balanceMinor,
          choice: choice,
          reason: reason,
        );
      } on ArgumentError catch (error) {
        throw InvalidCashReconciliationException(error.message as String);
      }

      int? transactionId;
      if (plan.adjusted) {
        transactionId = await txn.insert('transactions', {
          'type': plan.adjustmentType!.code,
          'amount_minor': plan.adjustmentAmountMinor,
          'account_id': accountId,
          'to_account_id': null,
          'category_id': null,
          'occurred_on': date,
          'note': 'Cash milano adjustment: ${plan.reason}',
        });
      }
      await txn.insert('cash_reconciliations', {
        'account_id': accountId,
        'counted_minor': plan.countedMinor,
        'app_balance_minor': plan.appBalanceMinor,
        'difference_minor': plan.differenceMinor,
        'adjusted': plan.adjusted ? 1 : 0,
        'transaction_id': transactionId,
        'reason': plan.reason,
        'reconciled_on': date,
      });
      return plan;
    });
  }

  /// Deletes one count and, when it adjusted the balance, its
  /// adjustment transaction in the same database transaction, so
  /// the balance reverses exactly. A record-only count changes
  /// no balance when deleted.
  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'cash_reconciliations',
        columns: ['transaction_id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidCashReconciliationException(
          'This count record no longer exists. Refresh and try again.',
        );
      }
      // Record first: it links to the transaction (ON DELETE
      // RESTRICT), so the transaction cannot go first.
      await txn.delete(
        'cash_reconciliations',
        where: 'id = ?',
        whereArgs: [id],
      );
      final transactionId = rows.first['transaction_id'] as int?;
      if (transactionId != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [transactionId],
        );
      }
    });
  }
}
