import 'package:sqflite/sqflite.dart';

/// Thrown when the real database structure does not match what a migration
/// promises. The message is safe to show on screen. When this is thrown
/// while the database is opening, the change is rolled back, so no data is
/// changed.
class MigrationCheckException implements Exception {
  const MigrationCheckException(this.version, this.problem);

  final int version;
  final String problem;

  @override
  String toString() =>
      'Database check failed for migration v$version: $problem. '
      'Your data was not changed.';
}

/// Checks the REAL tables in the database against what a migration promises.
///
/// WHY: the version numbers (SQLite's user_version and the schema_migrations
/// table) are only notes. Notes can disagree with reality, for example if an
/// older build of the app ever opens a newer database. A check looks at the
/// actual tables, so we never trust the notes alone.
///
/// HOW TO ADD ONE: when you write a new migration that changes the shape of
/// a table (adds a rule, rebuilds a table, ...), add one line to [_checks]
/// in the same change. A migration without an entry is simply not checked.
class MigrationChecks {
  MigrationChecks._();

  static final Map<int, Future<void> Function(Database db)> _checks = {
    2: _checkAccountsV2,
    3: _checkBudgetsV3,
  };

  /// Runs the check for [version] (if there is one).
  static Future<void> verify(Database db, int version) async {
    final check = _checks[version];
    if (check != null) {
      await check(db);
    }
  }

  /// Migration v2 promise: the accounts table accepts any account type
  /// (no fixed type list) and account names ignore upper/lower case.
  ///
  /// Takes the table's CREATE TABLE text, so it can be tested without a
  /// database.
  static bool isAccountsV2Shape(String createTableSql) {
    final sql = createTableSql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');

    // "name TEXT ... COLLATE NOCASE" (the rule must belong to the name column).
    final nameIgnoresCase = RegExp(
      r'\bNAME\s+TEXT\b[^,]*\bCOLLATE\s+NOCASE',
    ).hasMatch(sql);

    // The old version 1 rule: CHECK (type IN ('cash', 'bank', 'wallet')).
    final hasFixedTypeList = RegExp(r'CHECK\s*\(\s*TYPE\s+IN').hasMatch(sql);

    return nameIgnoresCase && !hasFixedTypeList;
  }

  /// Migration v3 promise: the budgets table only accepts real months
  /// (01 to 12), amounts above zero, and one budget per category per month.
  ///
  /// Takes the table's CREATE TABLE text, so it can be tested without a
  /// database.
  static bool isBudgetsV3Shape(String createTableSql) {
    final sql = createTableSql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');

    // Months 01-09 and 10-12 are both spelled out (a generic "two digits"
    // rule would wrongly accept 2026-13 or 2026-00).
    final onlyRealMonths =
        sql.contains('-0[1-9]') && sql.contains('-1[0-2]');
    final positiveAmount = RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(sql);
    final onePerMonth = RegExp(
      r'UNIQUE\s*\(\s*CATEGORY_ID\s*,\s*MONTH\s*\)',
    ).hasMatch(sql);

    return onlyRealMonths && positiveAmount && onePerMonth;
  }

  static Future<void> _checkBudgetsV3(Database db) async {
    final sql = await _tableSql(db, 'budgets');
    if (sql == null) {
      throw const MigrationCheckException(3, 'the budgets table is missing');
    }
    if (!isBudgetsV3Shape(sql)) {
      throw const MigrationCheckException(
        3,
        'the budgets table does not have the expected structure',
      );
    }
  }

  static Future<void> _checkAccountsV2(Database db) async {
    final sql = await _tableSql(db, 'accounts');
    if (sql == null) {
      throw const MigrationCheckException(2, 'the accounts table is missing');
    }
    if (!isAccountsV2Shape(sql)) {
      throw const MigrationCheckException(
        2,
        'the accounts table does not have the expected structure',
      );
    }
  }

  static Future<String?> _tableSql(Database db, String tableName) async {
    final rows = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'table' AND name = ?",
      [tableName],
    );
    if (rows.isEmpty) return null;
    return rows.first['sql'] as String?;
  }
}
