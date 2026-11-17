import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/migration_checks.dart';

// The accounts table exactly as SQLite stores it after migration v1 and v2.
const String _accountsAfterV1 = '''
CREATE TABLE accounts (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  name                  TEXT    NOT NULL UNIQUE,
  type                  TEXT    NOT NULL CHECK (type IN ('cash', 'bank', 'wallet')),
  currency_code         TEXT    NOT NULL DEFAULT 'QAR',
  opening_balance_minor INTEGER NOT NULL DEFAULT 0,
  is_archived           INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)''';

const String _accountsAfterV2 = '''
CREATE TABLE accounts (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  name                  TEXT    NOT NULL UNIQUE COLLATE NOCASE,
  type                  TEXT    NOT NULL,
  currency_code         TEXT    NOT NULL DEFAULT 'QAR',
  opening_balance_minor INTEGER NOT NULL DEFAULT 0,
  is_archived           INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)''';

void main() {
  group('MigrationChecks.isAccountsV2Shape', () {
    test('accepts the accounts table created by migration v2', () {
      expect(MigrationChecks.isAccountsV2Shape(_accountsAfterV2), isTrue);
    });

    test('rejects the old version 1 table (fixed types, case-sensitive name)',
        () {
      expect(MigrationChecks.isAccountsV2Shape(_accountsAfterV1), isFalse);
    });

    test('ignores upper/lower case and extra spaces in the SQL text', () {
      const sql =
          'create table accounts (id integer, name   text not null unique   '
          'collate   nocase, type text not null)';
      expect(MigrationChecks.isAccountsV2Shape(sql), isTrue);
    });

    test('rejects a table where NOCASE belongs to another column', () {
      const sql = 'CREATE TABLE accounts (id INTEGER, name TEXT NOT NULL '
          'UNIQUE, type TEXT NOT NULL, currency_code TEXT COLLATE NOCASE)';
      expect(MigrationChecks.isAccountsV2Shape(sql), isFalse);
    });

    test('rejects a table that still has the fixed type list', () {
      const sql = "CREATE TABLE accounts (id INTEGER, name TEXT NOT NULL "
          "UNIQUE COLLATE NOCASE, type TEXT NOT NULL CHECK (type IN ('cash')))";
      expect(MigrationChecks.isAccountsV2Shape(sql), isFalse);
    });
  });

  test('MigrationCheckException message says the data was not changed', () {
    const error = MigrationCheckException(2, 'something is wrong');
    expect(error.toString(), contains('migration v2'));
    expect(error.toString(), contains('Your data was not changed'));
  });
}
