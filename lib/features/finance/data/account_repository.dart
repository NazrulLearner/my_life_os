import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/account.dart';
import '../domain/account_type.dart';
import '../domain/delete_impact.dart';

/// Thrown when another account already uses the name (upper/lower case
/// does not matter: "Cash" and "cash" are the same name).
class DuplicateAccountNameException implements Exception {
  const DuplicateAccountNameException(this.name);

  final String name;

  @override
  String toString() => 'An account called "$name" already exists.';
}

/// Thrown when an account cannot be archived because savings goals still
/// hold money in it.
class AccountHasSetAsideMoneyException implements Exception {
  const AccountHasSetAsideMoneyException(this.setAsideMinor);

  final int setAsideMinor;

  @override
  String toString() =>
      'This account still has ${Money.format(setAsideMinor)} set aside for '
      'savings goals. Take the money out of the goals first, then archive '
      'the account.';
}

/// Thrown when an account cannot be archived because an unsettled
/// Dena-Paona loan still moves money through it.
class AccountHasOpenLoanException implements Exception {
  const AccountHasOpenLoanException();

  @override
  String toString() =>
      'This account is used by an unsettled Dena-Paona loan. '
      'Settle or delete the loan first, then archive the account.';
}

/// The only place that reads and writes accounts in SQLite.
/// Screens never write SQL; they ask this class.
class AccountRepository {
  AccountRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// Balance = opening balance + money in - money out.
  ///   income   -> adds to account_id
  ///   expense  -> subtracts from account_id
  ///   transfer -> subtracts from account_id, adds to to_account_id
  ///   loan_out -> subtracts (lent, or a dena repaid)
  ///   loan_in  -> adds (borrowed, or a paona received back)
  ///   adjustment_out -> subtracts (counted cash was less)
  ///   adjustment_in  -> adds (counted cash was more)
  /// Loan and adjustment movements move the balance but are never
  /// income/expense, so reports never count them.
  /// Nothing is saved: it is calculated every time, so it cannot go wrong.
  ///
  /// Only transactions dated today or earlier count (`occurred_on <= ?`).
  /// A future-dated transaction changes no balance until its date arrives.
  static const String _activeAccountsWithBalanceSql = '''
SELECT a.id,
       a.name,
       a.type,
       a.currency_code,
       a.opening_balance_minor,
       a.is_archived,
       a.opening_balance_minor + COALESCE(SUM(CASE
         WHEN t.type = 'income'   AND t.account_id    = a.id THEN  t.amount_minor
         WHEN t.type = 'expense'  AND t.account_id    = a.id THEN -t.amount_minor
         WHEN t.type = 'transfer' AND t.account_id    = a.id THEN -t.amount_minor
         WHEN t.type = 'transfer' AND t.to_account_id = a.id THEN  t.amount_minor
         WHEN t.type = 'loan_out' AND t.account_id    = a.id THEN -t.amount_minor
         WHEN t.type = 'loan_in'  AND t.account_id    = a.id THEN  t.amount_minor
         WHEN t.type = 'adjustment_out' AND t.account_id = a.id THEN -t.amount_minor
         WHEN t.type = 'adjustment_in'  AND t.account_id = a.id THEN  t.amount_minor
         ELSE 0 END), 0) AS balance_minor,
       COALESCE((SELECT SUM(s.amount_minor)
                 FROM savings_allocations s
                 WHERE s.account_id = a.id), 0) AS set_aside_minor
FROM accounts a
LEFT JOIN transactions t
  ON (t.account_id = a.id OR t.to_account_id = a.id)
 AND t.occurred_on <= ?
WHERE a.is_archived = ?
GROUP BY a.id
ORDER BY a.name
''';

  /// All accounts that are not archived, with their calculated balances.
  Future<List<AccountWithBalance>> getActiveAccountsWithBalance() =>
      _getAccountsWithBalance(archived: false);

  /// Archived accounts, so they stay findable (unarchive or delete)
  /// instead of disappearing when archived.
  Future<List<AccountWithBalance>> getArchivedAccountsWithBalance() =>
      _getAccountsWithBalance(archived: true);

  Future<List<AccountWithBalance>> _getAccountsWithBalance({
    required bool archived,
  }) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(_activeAccountsWithBalanceSql, [
      AppDates.today(),
      archived ? 1 : 0,
    ]);

    return rows.map((row) {
      return AccountWithBalance(
        account: Account(
          id: row['id'] as int,
          name: row['name'] as String,
          type: AccountType.fromCode(row['type'] as String),
          currencyCode: row['currency_code'] as String,
          openingBalanceMinor: row['opening_balance_minor'] as int,
          isArchived: row['is_archived'] == 1,
        ),
        balanceMinor: row['balance_minor'] as int,
        setAsideMinor: (row['set_aside_minor'] as num).toInt(),
      );
    }).toList();
  }

  /// Same balance rule as the list above, for ONE account. Used by the
  /// savings code inside its own database transaction, so it checks the
  /// balance and writes the allocation without anything changing in between.
  static const String _oneAccountSql = '''
SELECT a.is_archived,
       a.opening_balance_minor + COALESCE((
         SELECT SUM(CASE
           WHEN t.type = 'income'   AND t.account_id    = a.id THEN  t.amount_minor
           WHEN t.type = 'expense'  AND t.account_id    = a.id THEN -t.amount_minor
           WHEN t.type = 'transfer' AND t.account_id    = a.id THEN -t.amount_minor
           WHEN t.type = 'transfer' AND t.to_account_id = a.id THEN  t.amount_minor
           WHEN t.type = 'loan_out' AND t.account_id    = a.id THEN -t.amount_minor
           WHEN t.type = 'loan_in'  AND t.account_id    = a.id THEN  t.amount_minor
           WHEN t.type = 'adjustment_out' AND t.account_id = a.id THEN -t.amount_minor
           WHEN t.type = 'adjustment_in'  AND t.account_id = a.id THEN  t.amount_minor
           ELSE 0 END)
         FROM transactions t
         WHERE (t.account_id = a.id OR t.to_account_id = a.id)
           AND t.occurred_on <= ?), 0) AS balance_minor,
       COALESCE((SELECT SUM(s.amount_minor)
                 FROM savings_allocations s
                 WHERE s.account_id = a.id), 0) AS set_aside_minor
FROM accounts a
WHERE a.id = ?
''';

  /// Balance and set-aside money of one account, or null when it does not
  /// exist. [today] is 'YYYY-MM-DD'.
  static Future<({int balanceMinor, int setAsideMinor, bool isArchived})?>
  readBalance(DatabaseExecutor db, int accountId, String today) async {
    final rows = await db.rawQuery(_oneAccountSql, [today, accountId]);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return (
      balanceMinor: (row['balance_minor'] as num).toInt(),
      setAsideMinor: (row['set_aside_minor'] as num).toInt(),
      isArchived: row['is_archived'] == 1,
    );
  }

  Future<void> add({
    required String name,
    required AccountType type,
    required int openingBalanceMinor,
  }) async {
    final db = await _appDatabase.database;
    await _translateDuplicateError(name, () {
      return db.insert('accounts', {
        'name': name,
        'type': type.code,
        'currency_code': AppConstants.defaultCurrency,
        'opening_balance_minor': openingBalanceMinor,
      });
    });
  }

  Future<void> update({
    required int id,
    required String name,
    required AccountType type,
    required int openingBalanceMinor,
  }) async {
    final db = await _appDatabase.database;
    await _translateDuplicateError(name, () {
      return db.update(
        'accounts',
        {
          'name': name,
          'type': type.code,
          'opening_balance_minor': openingBalanceMinor,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Hides the account but keeps it and all its transactions in the database.
  ///
  /// Refused while savings goals still hold money in the account, so that
  /// money can never be stuck in a hidden account.
  Future<void> archive(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount_minor), 0) AS set_aside_minor '
        'FROM savings_allocations WHERE account_id = ?',
        [id],
      );
      final setAside = (rows.first['set_aside_minor'] as num).toInt();
      if (setAside != 0) throw AccountHasSetAsideMoneyException(setAside);

      // An unsettled loan through this account must stay visible:
      // its remaining money is real, and hiding the account would
      // hide it from the total balance.
      final openLoans = await txn.rawQuery(
        'SELECT COUNT(*) AS c FROM loans l '
        'WHERE (l.account_id = ? OR EXISTS ('
        '  SELECT 1 FROM loan_payments p '
        '  WHERE p.loan_id = l.id AND p.account_id = ?)) '
        'AND l.amount_minor > COALESCE('
        '  (SELECT SUM(p2.amount_minor) FROM loan_payments p2 '
        '   WHERE p2.loan_id = l.id), 0)',
        [id, id],
      );
      if ((openLoans.first['c'] as num).toInt() > 0) {
        throw const AccountHasOpenLoanException();
      }

      await txn.update(
        'accounts',
        {
          'is_archived': 1,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Brings an archived account back to the active list.
  Future<void> unarchive(int id) async {
    final db = await _appDatabase.database;
    await db.update(
      'accounts',
      {
        'is_archived': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// Counts the linked rows [delete] would also remove, so the
  /// confirmation dialog can show them before anything is deleted.
  Future<DeleteImpact> deleteImpact(int id) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
      SELECT
        (SELECT COUNT(*) FROM transactions
          WHERE account_id = ? OR to_account_id = ?) AS transactions,
        (SELECT COUNT(*) FROM savings_allocations
          WHERE account_id = ?) AS allocations,
        (SELECT COUNT(*) FROM remittances
          WHERE account_id = ?) AS remittances,
        (SELECT COUNT(*) FROM work_receipts
          WHERE account_id = ?) AS work_receipts,
        (SELECT COUNT(*) FROM recurring_rules
          WHERE account_id = ?) AS recurring_rules,
        (SELECT COUNT(*) FROM loans
          WHERE account_id = ?) AS loans,
        (SELECT COUNT(*) FROM loan_payments
          WHERE account_id = ?
             OR loan_id IN (SELECT id FROM loans WHERE account_id = ?))
          AS loan_payments,
        (SELECT COUNT(*) FROM cash_reconciliations
          WHERE account_id = ?
             OR transaction_id IN (SELECT id FROM transactions
               WHERE account_id = ? OR to_account_id = ?))
          AS cash_reconciliations,
        (SELECT COUNT(*) FROM bills WHERE account_id = ?) AS bills,
        (SELECT COUNT(*) FROM bill_payments
          WHERE account_id = ?
             OR bill_id IN (SELECT id FROM bills WHERE account_id = ?)
             OR transaction_id IN (SELECT id FROM transactions
               WHERE account_id = ? OR to_account_id = ?))
          AS bill_payments,
        (SELECT COUNT(*) FROM salary_slips
          WHERE account_id = ?
             OR transaction_id IN (SELECT id FROM transactions
               WHERE account_id = ? OR to_account_id = ?))
          AS salary_slips,
        (SELECT COUNT(*) FROM salary_deductions
          WHERE slip_id IN (SELECT id FROM salary_slips
            WHERE account_id = ?
               OR transaction_id IN (SELECT id FROM transactions
                 WHERE account_id = ? OR to_account_id = ?)))
          AS salary_deductions,
        (SELECT COUNT(*) FROM home_entries
          WHERE remittance_id IN (SELECT id FROM remittances
            WHERE account_id = ?
               OR transaction_id IN (SELECT id FROM transactions
                 WHERE account_id = ? OR to_account_id = ?)))
          AS home_entries
      ''',
      [
        id, id, id, id, id, id, id, id, id, // up to loan_payments
        id, id, id, // cash_reconciliations
        id, // bills
        id, id, id, id, // bill_payments
        id, id, id, // salary_slips
        id, id, id, // salary_deductions
        id, id, id, // home_entries
      ],
    );
    final row = rows.first;
    return DeleteImpact(
      transactions: (row['transactions'] as num).toInt(),
      allocations: (row['allocations'] as num).toInt(),
      remittances: (row['remittances'] as num).toInt(),
      workReceipts: (row['work_receipts'] as num).toInt(),
      recurringRules: (row['recurring_rules'] as num).toInt(),
      loans: (row['loans'] as num).toInt(),
      loanPayments: (row['loan_payments'] as num).toInt(),
      cashReconciliations: (row['cash_reconciliations'] as num).toInt(),
      bills: (row['bills'] as num).toInt(),
      billPayments: (row['bill_payments'] as num).toInt(),
      salarySlips: (row['salary_slips'] as num).toInt(),
      salaryDeductions: (row['salary_deductions'] as num).toInt(),
      homeEntries: (row['home_entries'] as num).toInt(),
    );
  }

  /// Permanently deletes the account AND its linked data, in one
  /// transaction: its remittances, its savings allocations and every
  /// transaction that touches it (including transfers to/from other
  /// accounts, which changes those accounts' balances too). Remittances
  /// go first because each one links to its expense transaction.
  ///
  /// Owner decision (2026-12-20): delete is allowed, including for real
  /// data, after a confirmation that shows the [deleteImpact] counts.
  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      // Barir hishab entries linked to remittances that are about
      // to be deleted go first (they point at those remittances).
      await txn.rawDelete(
        'DELETE FROM home_entries WHERE remittance_id IN '
        '(SELECT id FROM remittances WHERE account_id = ? '
        'OR transaction_id IN (SELECT id FROM transactions '
        'WHERE account_id = ? OR to_account_id = ?))',
        [id, id, id],
      );
      // Recurring rules that default to this account go too (their
      // months first). A confirmed month of ANOTHER rule whose money
      // landed in this account becomes "skipped": its transaction is
      // deleted below, and the month must not ask (and post) again.
      await txn.rawDelete(
        'DELETE FROM recurring_occurrences WHERE rule_id IN '
        '(SELECT id FROM recurring_rules WHERE account_id = ?)',
        [id],
      );
      await txn.delete(
        'recurring_rules',
        where: 'account_id = ?',
        whereArgs: [id],
      );
      await txn.rawUpdate(
        "UPDATE recurring_occurrences SET status = 'skipped', "
        'transaction_id = NULL, snoozed_until = NULL '
        'WHERE transaction_id IN '
        '(SELECT id FROM transactions WHERE account_id = ?)',
        [id],
      );
      // Also remittances whose expense sits on this account (they
      // should always match account_id, but never let one block the
      // delete with a raw foreign-key error).
      await txn.rawDelete(
        'DELETE FROM remittances WHERE account_id = ? OR transaction_id IN '
        '(SELECT id FROM transactions WHERE account_id = ? '
        'OR to_account_id = ?)',
        [id, id, id],
      );
      // Work receipts whose income sits on this account go too, and
      // each entry's received total is recalculated, so the owed
      // amount grows back instead of pointing at deleted money.
      final receiptEntries = await txn.query(
        'work_receipts',
        columns: ['work_entry_id'],
        where: 'account_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'work_receipts',
        where: 'account_id = ?',
        whereArgs: [id],
      );
      for (final entryId
          in receiptEntries.map((r) => r['work_entry_id'] as int).toSet()) {
        await txn.rawUpdate(
          'UPDATE work_entries SET received_minor = COALESCE('
          '(SELECT SUM(amount_minor) FROM work_receipts '
          'WHERE work_entry_id = ?), 0) WHERE id = ?',
          [entryId, entryId],
        );
      }
      // Dena-Paona: payments made through this account go (the
      // loan stays, its remaining amount grows back), and loans
      // whose money moved through this account go with all their
      // payments. Their transactions are deleted below with every
      // other transaction touching this account; a deleted loan's
      // payment transactions on OTHER accounts must go here, or
      // those balances would keep money from a deleted loan.
      final loanPaymentTx = await txn.rawQuery(
        'SELECT transaction_id FROM loan_payments '
        'WHERE loan_id IN (SELECT id FROM loans WHERE account_id = ?)',
        [id],
      );
      await txn.rawDelete(
        'DELETE FROM loan_payments WHERE account_id = ? '
        'OR loan_id IN (SELECT id FROM loans WHERE account_id = ?)',
        [id, id],
      );
      for (final row in loanPaymentTx) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [row['transaction_id']],
        );
      }
      await txn.delete('loans', where: 'account_id = ?', whereArgs: [id]);
      // Cash milano records for this account go too; their
      // adjustment transactions are deleted below with every other
      // transaction touching this account.
      await txn.rawDelete(
        'DELETE FROM cash_reconciliations WHERE account_id = ? '
        'OR transaction_id IN (SELECT id FROM transactions '
        'WHERE account_id = ? OR to_account_id = ?)',
        [id, id, id],
      );
      // Bills that pay from this account go with all their
      // payments; a deleted bill's payment transactions on OTHER
      // accounts must go here, or those balances would keep
      // expenses from a deleted bill. Payments from this account
      // for other bills go too (the bill stays, the period opens
      // again), like loan payments above.
      final billPaymentTx = await txn.rawQuery(
        'SELECT transaction_id FROM bill_payments '
        'WHERE bill_id IN (SELECT id FROM bills WHERE account_id = ?)',
        [id],
      );
      await txn.rawDelete(
        'DELETE FROM bill_payments WHERE account_id = ? '
        'OR bill_id IN (SELECT id FROM bills WHERE account_id = ?) '
        'OR transaction_id IN (SELECT id FROM transactions '
        'WHERE account_id = ? OR to_account_id = ?)',
        [id, id, id, id],
      );
      for (final row in billPaymentTx) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [row['transaction_id']],
        );
      }
      await txn.delete('bills', where: 'account_id = ?', whereArgs: [id]);
      // Salary slips whose money landed here go with their
      // deductions; a slip transaction on another account (should
      // not happen) must go too, or that balance would keep
      // income from a deleted slip.
      final salaryTx = await txn.rawQuery(
        'SELECT transaction_id FROM salary_slips '
        'WHERE account_id = ? AND transaction_id IS NOT NULL',
        [id],
      );
      await txn.rawDelete(
        'DELETE FROM salary_deductions WHERE slip_id IN '
        '(SELECT id FROM salary_slips WHERE account_id = ? '
        'OR transaction_id IN (SELECT id FROM transactions '
        'WHERE account_id = ? OR to_account_id = ?))',
        [id, id, id],
      );
      await txn.rawDelete(
        'DELETE FROM salary_slips WHERE account_id = ? '
        'OR transaction_id IN (SELECT id FROM transactions '
        'WHERE account_id = ? OR to_account_id = ?)',
        [id, id, id],
      );
      for (final row in salaryTx) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [row['transaction_id']],
        );
      }
      await txn.delete(
        'savings_allocations',
        where: 'account_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'transactions',
        where: 'account_id = ? OR to_account_id = ?',
        whereArgs: [id, id],
      );
      final count = await txn.delete(
        'accounts',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw StateError('This account no longer exists.');
      }
    });
  }

  /// Turns the database's "name already used" error into a clear one.
  Future<void> _translateDuplicateError(
    String name,
    Future<int> Function() action,
  ) async {
    try {
      await action();
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) {
        throw DuplicateAccountNameException(name);
      }
      rethrow;
    }
  }
}
