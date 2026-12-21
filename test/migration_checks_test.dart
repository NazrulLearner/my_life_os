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

// The budgets table exactly as written by migration v3.
const String _budgetsAfterV3 = '''
CREATE TABLE budgets (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  category_id  INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT,
  month        TEXT    NOT NULL CHECK (
    (month GLOB '[0-9][0-9][0-9][0-9]-0[1-9]' OR month GLOB '[0-9][0-9][0-9][0-9]-1[0-2]')
    AND CAST(substr(month, 1, 4) AS INTEGER) BETWEEN 2000 AND 2100
  ),
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  created_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (category_id, month)
)''';

// The two savings tables exactly as written by migration v4.
const String _goalsAfterV4 = '''
CREATE TABLE savings_goals (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  name         TEXT    NOT NULL UNIQUE COLLATE NOCASE CHECK (length(trim(name)) > 0),
  target_minor INTEGER NOT NULL CHECK (target_minor > 0),
  target_date  TEXT    CHECK (
    target_date IS NULL
    OR (target_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(target_date) IS NOT NULL
        AND date(target_date) = target_date)
  ),
  note         TEXT,
  is_archived  INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1))
)''';

const String _allocationsAfterV4 = '''
CREATE TABLE savings_allocations (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  goal_id      INTEGER NOT NULL REFERENCES savings_goals (id) ON DELETE RESTRICT,
  account_id   INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  amount_minor INTEGER NOT NULL CHECK (amount_minor <> 0),
  occurred_on  TEXT    NOT NULL CHECK (
    occurred_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(occurred_on) IS NOT NULL
    AND date(occurred_on) = occurred_on
  ),
  note         TEXT
)''';

// The remittances table exactly as written by migration v5.
const String _remittancesAfterV5 = '''
CREATE TABLE remittances (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  receiver_name         TEXT    NOT NULL CHECK (length(trim(receiver_name)) > 0),
  amount_sent_minor     INTEGER NOT NULL CHECK (amount_sent_minor > 0),
  fee_minor             INTEGER NOT NULL DEFAULT 0 CHECK (fee_minor >= 0),
  exchange_rate_micro   INTEGER NOT NULL CHECK (exchange_rate_micro > 0),
  amount_received_minor INTEGER NOT NULL CHECK (amount_received_minor > 0),
  method                TEXT    NOT NULL CHECK (
    method IN ('bank', 'mobile_banking', 'exchange_house', 'cash', 'other')
  ),
  status                TEXT    NOT NULL DEFAULT 'sent' CHECK (
    status IN ('sent', 'received')
  ),
  sent_on               TEXT    NOT NULL CHECK (
    sent_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(sent_on) IS NOT NULL
    AND date(sent_on) = sent_on
  ),
  received_on           TEXT    CHECK (
    received_on IS NULL
    OR (received_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(received_on) IS NOT NULL
        AND date(received_on) = received_on
        AND received_on >= sent_on)
  ),
  reference             TEXT,
  note                  TEXT,
  account_id            INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id        INTEGER UNIQUE REFERENCES transactions (id) ON DELETE RESTRICT,
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''';

// The tasks table exactly as written by migration v6.
const String _tasksAfterV6 = '''
CREATE TABLE tasks (
  id                      INTEGER PRIMARY KEY AUTOINCREMENT,
  title                   TEXT    NOT NULL CHECK (length(trim(title)) > 0),
  note                    TEXT,
  due_date                TEXT    CHECK (
    due_date IS NULL
    OR (due_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(due_date) IS NOT NULL
        AND date(due_date) = due_date)
  ),
  due_time                TEXT    CHECK (
    due_time IS NULL
    OR due_time GLOB '[0-1][0-9]:[0-5][0-9]'
    OR due_time GLOB '2[0-3]:[0-5][0-9]'
  ),
  priority                TEXT    NOT NULL DEFAULT 'normal' CHECK (
    priority IN ('low', 'normal', 'high')
  ),
  is_done                 INTEGER NOT NULL DEFAULT 0 CHECK (is_done IN (0, 1)),
  completed_at            TEXT,
  reminder_minutes_before INTEGER CHECK (
    reminder_minutes_before IS NULL
    OR reminder_minutes_before IN (0, 15, 60, 1440)
  ),
  created_at              TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at              TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    (is_done = 0 AND completed_at IS NULL)
    OR (is_done = 1 AND completed_at IS NOT NULL)
  ),
  CHECK (
    reminder_minutes_before IS NULL
    OR (due_date IS NOT NULL AND due_time IS NOT NULL)
  )
)
''';

// The work tables exactly as written by migration v7.
const String _workEntriesAfterV7 = '''
CREATE TABLE work_entries (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  kind             TEXT    NOT NULL CHECK (kind IN ('duty', 'extra')),
  work_date        TEXT    NOT NULL CHECK (
    work_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(work_date) IS NOT NULL
    AND date(work_date) = work_date
  ),
  basic_minutes    INTEGER NOT NULL DEFAULT 600 CHECK (
    basic_minutes >= 0 AND basic_minutes <= 1440
  ),
  overtime_minutes INTEGER NOT NULL DEFAULT 0 CHECK (
    overtime_minutes >= 0 AND overtime_minutes <= 1440
  ),
  title            TEXT,
  person_name      TEXT,
  promised_minor   INTEGER CHECK (promised_minor IS NULL OR promised_minor >= 0),
  received_minor   INTEGER NOT NULL DEFAULT 0 CHECK (received_minor >= 0),
  currency_code    TEXT    NOT NULL DEFAULT 'QAR' CHECK (currency_code = 'QAR'),
  note             TEXT,
  created_at       TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at       TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (promised_minor IS NULL OR received_minor <= promised_minor),
  CHECK (
    kind = 'duty'
    OR (title IS NOT NULL AND length(trim(title)) > 0
        AND person_name IS NOT NULL AND length(trim(person_name)) > 0)
  )
)
''';

const String _workReceiptsAfterV7 = '''
CREATE TABLE work_receipts (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  work_entry_id  INTEGER NOT NULL REFERENCES work_entries (id) ON DELETE RESTRICT,
  amount_minor   INTEGER NOT NULL CHECK (amount_minor > 0),
  received_on    TEXT    NOT NULL CHECK (
    received_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(received_on) IS NOT NULL
    AND date(received_on) = received_on
  ),
  account_id     INTEGER REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id INTEGER UNIQUE REFERENCES transactions (id) ON DELETE RESTRICT,
  note           TEXT,
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    (account_id IS NULL AND transaction_id IS NULL)
    OR (account_id IS NOT NULL AND transaction_id IS NOT NULL)
  )
)
''';

// The recurring tables exactly as written by migration v8.
const String _recurringRulesAfterV8 = '''
CREATE TABLE recurring_rules (
  id                 INTEGER PRIMARY KEY AUTOINCREMENT,
  kind               TEXT    NOT NULL CHECK (kind IN ('income', 'expense')),
  title              TEXT    NOT NULL CHECK (length(trim(title)) > 0),
  amount_minor       INTEGER CHECK (amount_minor IS NULL OR amount_minor > 0),
  account_id         INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  category_id        INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT,
  day_of_month       INTEGER CHECK (
    day_of_month IS NULL OR (day_of_month >= 1 AND day_of_month <= 31)
  ),
  remind_days_before INTEGER NOT NULL DEFAULT 3 CHECK (
    remind_days_before >= 0 AND remind_days_before <= 30
  ),
  is_active          INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  note               TEXT,
  created_at         TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at         TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''';

const String _recurringOccurrencesAfterV8 = '''
CREATE TABLE recurring_occurrences (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  rule_id        INTEGER NOT NULL REFERENCES recurring_rules (id) ON DELETE RESTRICT,
  period         TEXT    NOT NULL CHECK (
    (period GLOB '[0-9][0-9][0-9][0-9]-0[1-9]' OR period GLOB '[0-9][0-9][0-9][0-9]-1[0-2]')
    AND CAST(substr(period, 1, 4) AS INTEGER) BETWEEN 2000 AND 2100
  ),
  status         TEXT    NOT NULL DEFAULT 'pending' CHECK (
    status IN ('pending', 'confirmed', 'skipped')
  ),
  transaction_id INTEGER UNIQUE REFERENCES transactions (id) ON DELETE RESTRICT,
  snoozed_until  TEXT    CHECK (
    snoozed_until IS NULL
    OR (snoozed_until GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(snoozed_until) IS NOT NULL
        AND date(snoozed_until) = snoozed_until)
  ),
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (rule_id, period),
  CHECK (
    (status = 'confirmed' AND transaction_id IS NOT NULL)
    OR (status IN ('pending', 'skipped') AND transaction_id IS NULL)
  ),
  CHECK (status = 'pending' OR snoozed_until IS NULL)
)
''';

void main() {
  group('MigrationChecks.isSavingsV4Shape', () {
    test('accepts the tables created by migration v4', () {
      expect(
        MigrationChecks.isSavingsV4Shape(_goalsAfterV4, _allocationsAfterV4),
        isTrue,
      );
    });

    test('rejects goal names that are case-sensitive', () {
      final goals = _goalsAfterV4.replaceAll('COLLATE NOCASE ', '');
      expect(
        MigrationChecks.isSavingsV4Shape(goals, _allocationsAfterV4),
        isFalse,
      );
    });

    test('rejects a goal target that may be zero', () {
      final goals = _goalsAfterV4.replaceAll(
        'target_minor > 0',
        'target_minor >= 0',
      );
      expect(
        MigrationChecks.isSavingsV4Shape(goals, _allocationsAfterV4),
        isFalse,
      );
    });

    test('rejects dates that are not checked as real dates', () {
      final goals = _goalsAfterV4.replaceAll(
        'AND date(target_date) = target_date',
        '',
      );
      final allocations = _allocationsAfterV4.replaceAll(
        'AND date(occurred_on) = occurred_on',
        '',
      );
      expect(
        MigrationChecks.isSavingsV4Shape(goals, _allocationsAfterV4),
        isFalse,
      );
      expect(
        MigrationChecks.isSavingsV4Shape(_goalsAfterV4, allocations),
        isFalse,
      );
    });

    test(
      'rejects a date check without the NULL guard (2026-13-01 would pass)',
      () {
        final goals = _goalsAfterV4.replaceAll(
          'AND date(target_date) IS NOT NULL',
          '',
        );
        final allocations = _allocationsAfterV4.replaceAll(
          'AND date(occurred_on) IS NOT NULL',
          '',
        );
        expect(
          MigrationChecks.isSavingsV4Shape(goals, _allocationsAfterV4),
          isFalse,
        );
        expect(
          MigrationChecks.isSavingsV4Shape(_goalsAfterV4, allocations),
          isFalse,
        );
      },
    );

    test('rejects an allocation that may be zero', () {
      final allocations = _allocationsAfterV4.replaceAll(
        'amount_minor <> 0',
        'amount_minor >= 0',
      );
      expect(
        MigrationChecks.isSavingsV4Shape(_goalsAfterV4, allocations),
        isFalse,
      );
    });
  });

  group('MigrationChecks.isBudgetsV3Shape', () {
    test('accepts the budgets table created by migration v3', () {
      expect(MigrationChecks.isBudgetsV3Shape(_budgetsAfterV3), isTrue);
    });

    test('rejects a generic two-digit month rule', () {
      final sql = _budgetsAfterV3
          .replaceAll("0[1-9]", "[0-9]")
          .replaceAll("1[0-2]", "[0-9]");
      expect(MigrationChecks.isBudgetsV3Shape(sql), isFalse);
    });

    test('rejects a table without the one-budget-per-month rule', () {
      final sql = _budgetsAfterV3.replaceAll(
        'UNIQUE (category_id, month)',
        'CHECK (1)',
      );
      expect(MigrationChecks.isBudgetsV3Shape(sql), isFalse);
    });

    test('rejects a table that allows zero amounts', () {
      final sql = _budgetsAfterV3.replaceAll(
        'amount_minor > 0',
        'amount_minor >= 0',
      );
      expect(MigrationChecks.isBudgetsV3Shape(sql), isFalse);
    });
  });

  group('MigrationChecks.isAccountsV2Shape', () {
    test('accepts the accounts table created by migration v2', () {
      expect(MigrationChecks.isAccountsV2Shape(_accountsAfterV2), isTrue);
    });

    test(
      'rejects the old version 1 table (fixed types, case-sensitive name)',
      () {
        expect(MigrationChecks.isAccountsV2Shape(_accountsAfterV1), isFalse);
      },
    );

    test('ignores upper/lower case and extra spaces in the SQL text', () {
      const sql =
          'create table accounts (id integer, name   text not null unique   '
          'collate   nocase, type text not null)';
      expect(MigrationChecks.isAccountsV2Shape(sql), isTrue);
    });

    test('rejects a table where NOCASE belongs to another column', () {
      const sql =
          'CREATE TABLE accounts (id INTEGER, name TEXT NOT NULL '
          'UNIQUE, type TEXT NOT NULL, currency_code TEXT COLLATE NOCASE)';
      expect(MigrationChecks.isAccountsV2Shape(sql), isFalse);
    });

    test('rejects a table that still has the fixed type list', () {
      const sql =
          "CREATE TABLE accounts (id INTEGER, name TEXT NOT NULL "
          "UNIQUE COLLATE NOCASE, type TEXT NOT NULL CHECK (type IN ('cash')))";
      expect(MigrationChecks.isAccountsV2Shape(sql), isFalse);
    });
  });

  group('MigrationChecks.isRemittancesV5Shape', () {
    test('accepts the remittances table created by migration v5', () {
      expect(MigrationChecks.isRemittancesV5Shape(_remittancesAfterV5), isTrue);
    });

    test('rejects a table that allows a negative fee', () {
      final sql = _remittancesAfterV5.replaceAll(
        'fee_minor             INTEGER NOT NULL DEFAULT 0 CHECK (fee_minor >= 0)',
        'fee_minor             INTEGER NOT NULL DEFAULT 0',
      );
      expect(MigrationChecks.isRemittancesV5Shape(sql), isFalse);
    });

    test('rejects a table without the unique transaction link', () {
      final sql = _remittancesAfterV5.replaceAll(
        'transaction_id        INTEGER UNIQUE',
        'transaction_id        INTEGER',
      );
      expect(MigrationChecks.isRemittancesV5Shape(sql), isFalse);
    });

    test('rejects a table that allows received before sent', () {
      final sql = _remittancesAfterV5.replaceAll(
        'AND received_on >= sent_on',
        '',
      );
      expect(MigrationChecks.isRemittancesV5Shape(sql), isFalse);
    });
  });

  group('MigrationChecks.isTasksV6Shape', () {
    test('accepts the tasks table created by migration v6', () {
      expect(MigrationChecks.isTasksV6Shape(_tasksAfterV6), isTrue);
    });

    test('rejects a table that allows an empty title', () {
      final sql = _tasksAfterV6.replaceAll(
        'CHECK (length(trim(title)) > 0)',
        '',
      );
      expect(MigrationChecks.isTasksV6Shape(sql), isFalse);
    });

    test('rejects a generic two-digit hour rule (24:00 would pass)', () {
      final sql = _tasksAfterV6
          .replaceAll("'[0-1][0-9]:[0-5][0-9]'", "'[0-9][0-9]:[0-5][0-9]'")
          .replaceAll("OR due_time GLOB '2[0-3]:[0-5][0-9]'", '');
      expect(MigrationChecks.isTasksV6Shape(sql), isFalse);
    });

    test('rejects a reminder without a due date and time', () {
      final sql = _tasksAfterV6.replaceAll(
        'OR (due_date IS NOT NULL AND due_time IS NOT NULL)',
        'OR due_date IS NOT NULL',
      );
      expect(MigrationChecks.isTasksV6Shape(sql), isFalse);
    });

    test('rejects done tasks without a completed moment', () {
      final sql = _tasksAfterV6.replaceAll(
        'OR (is_done = 1 AND completed_at IS NOT NULL)',
        'OR is_done = 1',
      );
      expect(MigrationChecks.isTasksV6Shape(sql), isFalse);
    });
  });

  group('MigrationChecks.isWorkV7Shape', () {
    test('accepts the work tables created by migration v7', () {
      expect(
        MigrationChecks.isWorkV7Shape(
          _workEntriesAfterV7,
          _workReceiptsAfterV7,
        ),
        isTrue,
      );
    });

    test('rejects received above the promised amount', () {
      final sql = _workEntriesAfterV7.replaceAll(
        'received_minor <= promised_minor',
        'received_minor >= 0',
      );
      expect(MigrationChecks.isWorkV7Shape(sql, _workReceiptsAfterV7), isFalse);
    });

    test('rejects extra work without a person', () {
      final sql = _workEntriesAfterV7.replaceAll(
        'length(trim(person_name)) > 0',
        'length(person_name) >= 0',
      );
      expect(MigrationChecks.isWorkV7Shape(sql, _workReceiptsAfterV7), isFalse);
    });

    test('rejects a receipt without the unique income link', () {
      final sql = _workReceiptsAfterV7.replaceAll(
        'transaction_id INTEGER UNIQUE',
        'transaction_id INTEGER',
      );
      expect(MigrationChecks.isWorkV7Shape(_workEntriesAfterV7, sql), isFalse);
    });

    test('rejects a fake work date', () {
      final sql = _workEntriesAfterV7.replaceAll(
        'AND date(work_date) = work_date',
        '',
      );
      expect(MigrationChecks.isWorkV7Shape(sql, _workReceiptsAfterV7), isFalse);
    });
  });

  group('MigrationChecks.isRecurringV8Shape', () {
    test('accepts the recurring tables created by migration v8', () {
      expect(
        MigrationChecks.isRecurringV8Shape(
          _recurringRulesAfterV8,
          _recurringOccurrencesAfterV8,
        ),
        isTrue,
      );
    });

    test('rejects a salary amount that cannot vary (no NULL)', () {
      final sql = _recurringRulesAfterV8.replaceAll(
        'amount_minor IS NULL OR amount_minor > 0',
        'amount_minor > 0',
      );
      expect(
        MigrationChecks.isRecurringV8Shape(sql, _recurringOccurrencesAfterV8),
        isFalse,
      );
    });

    test('rejects a day of month outside 1..31', () {
      final sql = _recurringRulesAfterV8.replaceAll(
        'day_of_month <= 31',
        'day_of_month <= 99',
      );
      expect(
        MigrationChecks.isRecurringV8Shape(sql, _recurringOccurrencesAfterV8),
        isFalse,
      );
    });

    test('rejects two occurrences for one rule in one month', () {
      final sql = _recurringOccurrencesAfterV8.replaceAll(
        'UNIQUE (rule_id, period),',
        '',
      );
      expect(
        MigrationChecks.isRecurringV8Shape(_recurringRulesAfterV8, sql),
        isFalse,
      );
    });

    test('rejects a confirmed month without its one transaction', () {
      final sql = _recurringOccurrencesAfterV8.replaceAll(
        'transaction_id INTEGER UNIQUE',
        'transaction_id INTEGER',
      );
      expect(
        MigrationChecks.isRecurringV8Shape(_recurringRulesAfterV8, sql),
        isFalse,
      );
    });
  });

  test('MigrationCheckException message says the data was not changed', () {
    const error = MigrationCheckException(2, 'something is wrong');
    expect(error.toString(), contains('migration v2'));
    expect(error.toString(), contains('Your data was not changed'));
  });
}
