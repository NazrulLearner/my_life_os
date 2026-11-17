import 'package:sqflite/sqflite.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/account.dart';
import '../domain/account_type.dart';

/// Thrown when another account already uses the name (upper/lower case
/// does not matter: "Cash" and "cash" are the same name).
class DuplicateAccountNameException implements Exception {
  const DuplicateAccountNameException(this.name);

  final String name;

  @override
  String toString() => 'An account called "$name" already exists.';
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
       a.opening_balance_minor + COALESCE(SUM(CASE
         WHEN t.type = 'income'   AND t.account_id    = a.id THEN  t.amount_minor
         WHEN t.type = 'expense'  AND t.account_id    = a.id THEN -t.amount_minor
         WHEN t.type = 'transfer' AND t.account_id    = a.id THEN -t.amount_minor
         WHEN t.type = 'transfer' AND t.to_account_id = a.id THEN  t.amount_minor
         ELSE 0 END), 0) AS balance_minor
FROM accounts a
LEFT JOIN transactions t
  ON (t.account_id = a.id OR t.to_account_id = a.id)
 AND t.occurred_on <= ?
WHERE a.is_archived = 0
GROUP BY a.id
ORDER BY a.name
''';

  /// All accounts that are not archived, with their calculated balances.
  Future<List<AccountWithBalance>> getActiveAccountsWithBalance() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(_activeAccountsWithBalanceSql, [
      AppDates.today(),
    ]);

    return rows.map((row) {
      return AccountWithBalance(
        account: Account(
          id: row['id'] as int,
          name: row['name'] as String,
          type: AccountType.fromCode(row['type'] as String),
          currencyCode: row['currency_code'] as String,
          openingBalanceMinor: row['opening_balance_minor'] as int,
        ),
        balanceMinor: row['balance_minor'] as int,
      );
    }).toList();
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
  Future<void> archive(int id) async {
    final db = await _appDatabase.database;
    await db.update(
      'accounts',
      {
        'is_archived': 1,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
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
