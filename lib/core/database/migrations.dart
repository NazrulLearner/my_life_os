/// One step in the history of the database structure.
class Migration {
  const Migration({
    required this.version,
    required this.description,
    required this.statements,
  });

  final int version;
  final String description;

  /// SQL commands run in order when this migration is applied.
  final List<String> statements;
}

/// The full history of the database.
///
/// RULES (important for a database you will keep for years):
///  1. Never edit a migration after you have run the app with it.
///  2. To change the database, add a NEW migration with the next version.
///  3. Money columns end in _minor and hold whole numbers (dirhams).
///  4. Dates are stored as text: 'YYYY-MM-DD' for dates, ISO-8601 for times.
class Migrations {
  Migrations._();

  static const List<Migration> all = [
    _v1,
    _v2,
    _v3,
    _v4,
    _v5,
    _v6,
    _v7,
    _v8,
    _v9,
    _v10,
    _v11,
    _v12,
  ];

  static int get latestVersion => all.last.version;

  // ---------------------------------------------------------------------
  // Version 1: settings, accounts, categories, transactions
  // ---------------------------------------------------------------------
  static const Migration _v1 = Migration(
    version: 1,
    description: 'Core finance tables: accounts, categories, transactions',
    statements: [
      // Records which migrations have been applied.
      '''
CREATE TABLE schema_migrations (
  version     INTEGER PRIMARY KEY,
  description TEXT    NOT NULL,
  applied_at  TEXT    NOT NULL
)
''',

      // Simple key/value settings (currency, theme choice later, etc.).
      '''
CREATE TABLE app_settings (
  key        TEXT PRIMARY KEY,
  value      TEXT NOT NULL,
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      '''
INSERT INTO app_settings (key, value) VALUES ('currency', 'QAR')
''',

      // Places where money lives: cash, bank, wallet.
      // The current balance is NOT stored. It is calculated from
      // opening_balance_minor + transactions, so it can never go out of sync.
      '''
CREATE TABLE accounts (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  name                  TEXT    NOT NULL UNIQUE,
  type                  TEXT    NOT NULL CHECK (type IN ('cash', 'bank', 'wallet')),
  currency_code         TEXT    NOT NULL DEFAULT 'QAR',
  opening_balance_minor INTEGER NOT NULL DEFAULT 0,
  is_archived           INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',

      // Income categories and expense categories.
      '''
CREATE TABLE categories (
  id          INTEGER PRIMARY KEY AUTOINCREMENT,
  name        TEXT    NOT NULL,
  kind        TEXT    NOT NULL CHECK (kind IN ('income', 'expense')),
  sort_order  INTEGER NOT NULL DEFAULT 0,
  is_archived INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  UNIQUE (name, kind)
)
''',
      '''
INSERT INTO categories (name, kind, sort_order) VALUES
  ('Salary',         'income',  1),
  ('Overtime',       'income',  2),
  ('Bonus',          'income',  3),
  ('Gift',           'income',  4),
  ('Business',       'income',  5),
  ('Other Income',   'income',  6),
  ('Food',           'expense', 1),
  ('Transport',      'expense', 2),
  ('Shopping',       'expense', 3),
  ('Bills',          'expense', 4),
  ('Medical',        'expense', 5),
  ('Family',         'expense', 6),
  ('Travel',         'expense', 7),
  ('Education',      'expense', 8),
  ('Other Expenses', 'expense', 9)
''',

      // Every money movement is ONE row here.
      //   income   : money comes INTO account_id
      //   expense  : money goes OUT OF account_id
      //   transfer : money goes OUT OF account_id and INTO to_account_id
      // A transfer has no category, so it can never be counted as
      // income or expense in reports.
      '''
CREATE TABLE transactions (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  type          TEXT    NOT NULL CHECK (type IN ('income', 'expense', 'transfer')),
  amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
  account_id    INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  to_account_id INTEGER REFERENCES accounts (id) ON DELETE RESTRICT,
  category_id   INTEGER REFERENCES categories (id) ON DELETE RESTRICT,
  occurred_on   TEXT    NOT NULL,
  note          TEXT,
  created_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    (type = 'transfer'
       AND to_account_id IS NOT NULL
       AND to_account_id <> account_id
       AND category_id IS NULL)
    OR
    (type IN ('income', 'expense')
       AND to_account_id IS NULL
       AND category_id IS NOT NULL)
  )
)
''',
      'CREATE INDEX idx_transactions_date ON transactions (occurred_on)',
      'CREATE INDEX idx_transactions_account ON transactions (account_id)',
      'CREATE INDEX idx_transactions_to_account ON transactions (to_account_id)',
      'CREATE INDEX idx_transactions_category ON transactions (category_id)',
      'CREATE INDEX idx_transactions_type_date ON transactions (type, occurred_on)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 2: accounts can have new types, and names ignore upper/lower case
  //
  // WHY: version 1 only allowed the types cash, bank and wallet inside the
  // database itself, and SQLite cannot remove that rule from an existing
  // table. So the accounts table is rebuilt once with the same columns,
  // minus the fixed type list. The allowed types now live in the app code
  // (account_type.dart), so a new type never needs a database change.
  // Also, UNIQUE COLLATE NOCASE makes "Cash" and "cash" count as the same name.
  //
  // SAFETY: the existing accounts are copied aside, the table is recreated,
  // and the accounts are copied back with the SAME ids, so every transaction
  // keeps pointing to the right account. defer_foreign_keys lets the table be
  // dropped for a moment; SQLite then re-checks every link when the migration
  // finishes. If anything fails, the whole migration is rolled back and your
  // data stays as it was.
  // ---------------------------------------------------------------------
  static const Migration _v2 = Migration(
    version: 2,
    description: 'Accounts: allow new account types, case-insensitive names',
    statements: [
      '''
PRAGMA defer_foreign_keys = ON
''',
      '''
CREATE TABLE accounts_v1_backup AS SELECT * FROM accounts
''',
      '''
DROP TABLE accounts
''',
      '''
CREATE TABLE accounts (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  name                  TEXT    NOT NULL UNIQUE COLLATE NOCASE,
  type                  TEXT    NOT NULL,
  currency_code         TEXT    NOT NULL DEFAULT 'QAR',
  opening_balance_minor INTEGER NOT NULL DEFAULT 0,
  is_archived           INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      '''
INSERT INTO accounts
  (id, name, type, currency_code, opening_balance_minor, is_archived, created_at, updated_at)
SELECT
  id, name, type, currency_code, opening_balance_minor, is_archived, created_at, updated_at
FROM accounts_v1_backup
''',
      '''
DROP TABLE accounts_v1_backup
''',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 3: monthly budgets
  //
  // One row = "a spending limit for ONE expense category in ONE month".
  //   month  : 'YYYY-MM'. Only real months 01..12 are accepted (the CHECK
  //            below rejects 2026-00, 2026-13, 2026-1, ...).
  //   UNIQUE : a category has at most one budget per month.
  //
  // The amount SPENT is never stored. It is calculated from transactions,
  // so it can never disagree with your real expenses.
  //
  // category_id uses ON DELETE RESTRICT, so a budget can never be
  // orphaned. (Deleting a category is allowed since 2026-12-20; the
  // repository deletes its budgets and transactions first, in one
  // transaction, after showing the counts.)
  //
  // SAFETY: this migration only CREATES a new table and an index. Accounts,
  // transactions and categories are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v3 = Migration(
    version: 3,
    description: 'Budgets: monthly spending limit per expense category',
    statements: [
      '''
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
)
''',
      'CREATE INDEX idx_budgets_month ON budgets (month)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 4: savings goals
  //
  // savings_goals       : WHAT you save for (name, target, optional date).
  // savings_allocations : money SET ASIDE for a goal inside a real account.
  //   amount_minor > 0 = money set aside, amount_minor < 0 = money taken back.
  //
  // An allocation does NOT move money and is NOT a transaction: the account
  // balance stays the same. It only reserves part of that balance.
  // "Saved" of a goal and "set aside" of an account are always CALCULATED
  // from this table, never stored, so they cannot disagree with it.
  //
  // Both links use ON DELETE RESTRICT, so the history can never be
  // orphaned. (Deleting a goal or account is allowed since 2026-12-20;
  // the repository deletes linked allocations/transactions first, in
  // one transaction, after showing the counts.)
  // Dates must be REAL calendar dates: date(x) = x rejects 2026-02-30.
  //
  // SAFETY: this migration only CREATES new tables and indexes. Accounts,
  // transactions, categories and budgets are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v4 = Migration(
    version: 4,
    description: 'Savings goals and savings allocations',
    statements: [
      '''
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
  is_archived  INTEGER NOT NULL DEFAULT 0 CHECK (is_archived IN (0, 1)),
  created_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      '''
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
  note         TEXT,
  created_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_savings_allocations_goal ON savings_allocations (goal_id)',
      'CREATE INDEX idx_savings_allocations_account ON savings_allocations (account_id)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 5: remittances (money sent home)
  //
  // One row = one time money was sent home. The QAR side is minor units
  // (dirhams), the BDT side is minor units (poisha). The exchange rate
  // (BDT per 1 QAR) is stored as whole MICRO-units (30.255 -> 30255000),
  // never as a decimal, so it is exact like the money columns.
  //
  // A remittance is linked to ONE expense transaction (amount sent + fee,
  // category "Remittance") through transaction_id, so the account balance
  // and reports count the money once, with no double entry. The link is
  // UNIQUE (one transaction belongs to at most one remittance) and both
  // links use ON DELETE RESTRICT: deleting an account or the Remittance
  // category deletes the remittance rows first, in the same transaction,
  // after a confirmation that shows the counts.
  //
  // Dates must be REAL calendar dates, and the received date cannot be
  // before the sent date.
  //
  // SAFETY: this migration only CREATES a new table and indexes. Existing
  // tables and data are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v5 = Migration(
    version: 5,
    description: 'Remittances: money sent home, linked to an expense',
    statements: [
      '''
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
''',
      'CREATE INDEX idx_remittances_sent_on ON remittances (sent_on)',
      'CREATE INDEX idx_remittances_account ON remittances (account_id)',
      'CREATE INDEX idx_remittances_receiver ON remittances (receiver_name)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 6: planner tasks
  //
  // One row = one thing to do. The due date ('YYYY-MM-DD') and due time
  // ('HH:MM', 24-hour) are both optional: a task with no date is a
  // "someday" task. A reminder (minutes before the due moment, one of
  // 0 / 15 / 60 / 1440) only makes sense with BOTH a date and a time,
  // so the table refuses a reminder without them.
  //
  // is_done and completed_at must agree: a done task always has the
  // moment it was finished, an open task never does.
  //
  // SAFETY: this migration only CREATES a new table and indexes.
  // Existing tables and data are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v6 = Migration(
    version: 6,
    description: 'Planner: tasks with due date, priority and reminders',
    statements: [
      '''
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
''',
      'CREATE INDEX idx_tasks_due_date ON tasks (due_date)',
      'CREATE INDEX idx_tasks_is_done ON tasks (is_done)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 7: work (duty days and extra work) and payments received
  //
  // work_entries: one row = one duty day OR one extra job (plumbing,
  // sewing, ...). Hours are stored as whole MINUTES, never decimals,
  // so half hours are exact. promised_minor is what was agreed (NULL =
  // not known / not entered; rates are never assumed). received_minor
  // is the total actually received so far, kept equal to the sum of
  // the entry's receipts by the repository in the same transaction.
  // There is at most ONE duty entry per date (partial unique index).
  //
  // work_receipts: one row = one payment received for an entry, so a
  // job can be paid in parts. A receipt may post ONE income
  // transaction into a chosen account (category "Work income");
  // transaction_id is UNIQUE so one income belongs to at most one
  // receipt. Links use ON DELETE RESTRICT: deleting an account or the
  // Work income category deletes the receipts first (and the entry's
  // received total is recalculated), after a confirmation with counts.
  //
  // SAFETY: this migration only CREATES new tables and indexes.
  // Existing tables and data are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v7 = Migration(
    version: 7,
    description: 'Work: duty days, extra jobs and payments received',
    statements: [
      '''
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
''',
      '''
CREATE UNIQUE INDEX idx_work_entries_one_duty_per_date
  ON work_entries (work_date) WHERE kind = 'duty'
''',
      'CREATE INDEX idx_work_entries_date ON work_entries (work_date)',
      'CREATE INDEX idx_work_entries_kind_date ON work_entries (kind, work_date)',
      '''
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
''',
      'CREATE INDEX idx_work_receipts_entry ON work_receipts (work_entry_id)',
      'CREATE INDEX idx_work_receipts_received_on ON work_receipts (received_on)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 8: recurring income / expense, ASK FIRST (owner choice
  // 2026-12-21, option 1: the app asks, he confirms, only then it posts)
  //
  // recurring_rules: one row = one monthly expectation, for example
  //   "Salary" or "Room rent". Two shapes, because his real life has both:
  //   - flexible (salary): amount_minor NULL (the amount varies / is not
  //     known) and day_of_month NULL (it may arrive on the 1st, the 10th
  //     or after the 25th). The app only asks "expected this month —
  //     received?" and he enters the real amount and real date then.
  //     Nothing is ever auto-posted and no date or amount is assumed.
  //   - fixed (room rent): amount known, day_of_month = 10, remind a
  //     few days before.
  //   account_id / category_id are the defaults offered when confirming;
  //   the account can still be changed in the confirm sheet.
  //
  // recurring_occurrences: one row = one month of one rule.
  //   period 'YYYY-MM', UNIQUE(rule_id, period) so a month can never be
  //   asked (or posted) twice. status pending -> confirmed (he tapped
  //   Confirm; exactly ONE transaction is created and linked, UNIQUE)
  //   or skipped (not this month). The confirmed amount and date live
  //   on that transaction, never copied here, so they cannot disagree.
  //   snoozed_until is the "remind me later" date of a pending month.
  //
  // Links use ON DELETE RESTRICT: deleting a rule deletes its
  // occurrences first but keeps the confirmed transactions (they become
  // ordinary transactions); deleting an account or category deletes
  // its rules first, after a confirmation that shows the counts.
  //
  // SAFETY: this migration only CREATES new tables and indexes.
  // Existing tables and data are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v8 = Migration(
    version: 8,
    description: 'Recurring income/expense: ask-first monthly rules',
    statements: [
      '''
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
''',
      'CREATE INDEX idx_recurring_rules_active ON recurring_rules (is_active)',
      'CREATE INDEX idx_recurring_rules_account ON recurring_rules (account_id)',
      'CREATE INDEX idx_recurring_rules_category ON recurring_rules (category_id)',
      '''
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
''',
      'CREATE INDEX idx_recurring_occurrences_rule ON recurring_occurrences (rule_id)',
      'CREATE INDEX idx_recurring_occurrences_status_period '
          'ON recurring_occurrences (status, period)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 9: work job / company profiles (owner design 2026-12-22)
  //
  // work_jobs: one row = one job, entered ONCE when the work starts:
  // company, site/workplace, who it came through (name + phone, global
  // format), pay type (hourly / daily / monthly fixed) with its
  // rate/amount in minor units, an optional overtime hourly rate, and
  // when pay arrives (daily / weekly on pay_day weekday 1-7 / every
  // 15 days anchored on start_date / monthly on pay_day 1-31, clamped
  // to the month's last day). Only the company is required; rates are
  // NULL when not known and are never assumed. is_active = 0 archives
  // a finished job (kept visible, can be unarchived).
  //
  // work_entries gains job_id (nullable): daily duty entries link to
  // the job so details are never re-typed. Old entries keep NULL and
  // keep working. ON DELETE RESTRICT: a job with linked entries
  // cannot be deleted (archive it instead); the repository explains.
  //
  // SAFETY: creates one table + index and adds one nullable column.
  // Existing rows and data are not touched.
  // ---------------------------------------------------------------------
  static const Migration _v9 = Migration(
    version: 9,
    description: 'Work jobs: company profiles entered once, duty links to them',
    statements: [
      '''
CREATE TABLE work_jobs (
  id                  INTEGER PRIMARY KEY AUTOINCREMENT,
  company             TEXT    NOT NULL CHECK (length(trim(company)) > 0),
  site                TEXT,
  contact_name        TEXT,
  contact_phone       TEXT,
  pay_type            TEXT    NOT NULL DEFAULT 'hourly' CHECK (
    pay_type IN ('hourly', 'daily', 'monthly')
  ),
  rate_minor          INTEGER CHECK (rate_minor IS NULL OR rate_minor > 0),
  overtime_rate_minor INTEGER CHECK (
    overtime_rate_minor IS NULL OR overtime_rate_minor > 0
  ),
  pay_schedule        TEXT    NOT NULL DEFAULT 'daily' CHECK (
    pay_schedule IN ('daily', 'weekly', 'every_15_days', 'monthly_date')
  ),
  pay_day             INTEGER CHECK (
    (pay_schedule = 'weekly'
       AND (pay_day IS NULL OR (pay_day >= 1 AND pay_day <= 7)))
    OR (pay_schedule = 'monthly_date'
       AND (pay_day IS NULL OR (pay_day >= 1 AND pay_day <= 31)))
    OR (pay_schedule IN ('daily', 'every_15_days') AND pay_day IS NULL)
  ),
  start_date          TEXT    NOT NULL CHECK (
    start_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(start_date) IS NOT NULL
    AND date(start_date) = start_date
  ),
  end_date            TEXT    CHECK (
    end_date IS NULL
    OR (end_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(end_date) IS NOT NULL
        AND date(end_date) = end_date
        AND end_date >= start_date)
  ),
  is_active           INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  note                TEXT,
  created_at          TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at          TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_work_jobs_active ON work_jobs (is_active)',
      '''
ALTER TABLE work_entries
  ADD COLUMN job_id INTEGER REFERENCES work_jobs (id) ON DELETE RESTRICT
''',
      'CREATE INDEX idx_work_entries_job ON work_entries (job_id)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 10: planner task repeat + daily reminder
  //
  // Additive columns on tasks only. repeat_kind none/daily/weekly/
  // monthly/yearly with an interval (every N), an end (until date OR
  // max occurrences OR neither = never ends), the anchor day so
  // 31 Jan -> 28 Feb -> 31 Mar, a series id (first occurrence's id)
  // and the occurrence number. reminder_daily = "every day until
  // done" at the due time. Existing rows get none/1/never defaults
  // and keep working unchanged.
  //
  // SAFETY: only ADD COLUMN with defaults; no data is touched.
  // ---------------------------------------------------------------------
  static const Migration _v10 = Migration(
    version: 10,
    description:
        'Planner: task repeat (daily/weekly/monthly/yearly) '
        'and every-day-until-done reminder',
    statements: [
      '''
ALTER TABLE tasks ADD COLUMN repeat_kind TEXT NOT NULL DEFAULT 'none'
  CHECK (repeat_kind IN ('none', 'daily', 'weekly', 'monthly', 'yearly'))
''',
      '''
ALTER TABLE tasks ADD COLUMN repeat_interval INTEGER NOT NULL DEFAULT 1
  CHECK (repeat_interval >= 1 AND repeat_interval <= 365)
''',
      '''
ALTER TABLE tasks ADD COLUMN repeat_until_date TEXT CHECK (
  repeat_until_date IS NULL
  OR (repeat_until_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
      AND date(repeat_until_date) IS NOT NULL
      AND date(repeat_until_date) = repeat_until_date)
)
''',
      '''
ALTER TABLE tasks ADD COLUMN repeat_max_count INTEGER
  CHECK (repeat_max_count IS NULL OR repeat_max_count >= 1)
''',
      '''
ALTER TABLE tasks ADD COLUMN repeat_anchor_day INTEGER
  CHECK (repeat_anchor_day IS NULL
         OR (repeat_anchor_day >= 1 AND repeat_anchor_day <= 31))
''',
      'ALTER TABLE tasks ADD COLUMN series_id INTEGER',
      '''
ALTER TABLE tasks ADD COLUMN occurrence_number INTEGER NOT NULL DEFAULT 1
  CHECK (occurrence_number >= 1)
''',
      '''
ALTER TABLE tasks ADD COLUMN reminder_daily INTEGER NOT NULL DEFAULT 0
  CHECK (reminder_daily IN (0, 1))
''',
      'CREATE INDEX idx_tasks_series ON tasks (series_id)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 11: Dena-Paona (loans given and taken)
  //
  // loans: one row = money lent to a person (kind 'gave', paona) or
  // borrowed from a person (kind 'took', dena). loan_payments: one
  // row = one part payment back. The remaining amount is always
  // calculated (principal - sum of payments), never stored, and a
  // loan is settled exactly when the remaining reaches zero.
  //
  // ACCOUNTING (the important part): lending is NOT an expense and a
  // repayment is NOT income. So the transactions table is rebuilt
  // once (the same way v2 rebuilt accounts) to allow two new types:
  //   loan_out : money leaves account_id (lent, or a dena repaid)
  //   loan_in  : money enters account_id (borrowed, or a paona back)
  // Balance queries count them like expense/income; monthly reports,
  // budgets and category totals only ever count income/expense, so
  // loan money can never inflate them. Loan movements have no
  // category and no destination account, enforced by the CHECK.
  //
  // Each loan and each payment owns exactly ONE transaction
  // (transaction_id UNIQUE, ON DELETE RESTRICT), like remittances
  // and work receipts. The repository writes both rows in one
  // database transaction, so the loan record and the balance can
  // never disagree. currency_code is copied from the account the
  // money moved through, so totals group by currency and a payment
  // must come back through an account of the same currency.
  //
  // Dates must be REAL calendar dates; a due date cannot be before
  // the loan date. Overpayment (payments adding up past the
  // principal) cannot be a table CHECK, so the repository refuses it
  // inside the same transaction that writes the payment, and backup
  // restore re-checks it.
  //
  // SAFETY: existing transactions are copied aside, the table is
  // recreated, and every row is copied back with the SAME id, so
  // remittances, work receipts and recurring months keep pointing
  // at the right transaction. defer_foreign_keys lets the table be
  // dropped for a moment; SQLite re-checks every link when the
  // migration finishes. If anything fails, the whole migration is
  // rolled back and your data stays as it was.
  // ---------------------------------------------------------------------
  static const Migration _v11 = Migration(
    version: 11,
    description: 'Dena-Paona: loans given/taken with part payments',
    statements: [
      '''
PRAGMA defer_foreign_keys = ON
''',
      '''
CREATE TABLE transactions_v10_backup AS SELECT * FROM transactions
''',
      '''
DROP TABLE transactions
''',
      '''
CREATE TABLE transactions (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  type          TEXT    NOT NULL CHECK (
    type IN ('income', 'expense', 'transfer', 'loan_out', 'loan_in')
  ),
  amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
  account_id    INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  to_account_id INTEGER REFERENCES accounts (id) ON DELETE RESTRICT,
  category_id   INTEGER REFERENCES categories (id) ON DELETE RESTRICT,
  occurred_on   TEXT    NOT NULL,
  note          TEXT,
  created_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    (type = 'transfer'
       AND to_account_id IS NOT NULL
       AND to_account_id <> account_id
       AND category_id IS NULL)
    OR
    (type IN ('income', 'expense')
       AND to_account_id IS NULL
       AND category_id IS NOT NULL)
    OR
    (type IN ('loan_out', 'loan_in')
       AND to_account_id IS NULL
       AND category_id IS NULL)
  )
)
''',
      '''
INSERT INTO transactions
  (id, type, amount_minor, account_id, to_account_id, category_id,
   occurred_on, note, created_at, updated_at)
SELECT
  id, type, amount_minor, account_id, to_account_id, category_id,
  occurred_on, note, created_at, updated_at
FROM transactions_v10_backup
''',
      '''
DROP TABLE transactions_v10_backup
''',
      'CREATE INDEX idx_transactions_date ON transactions (occurred_on)',
      'CREATE INDEX idx_transactions_account ON transactions (account_id)',
      'CREATE INDEX idx_transactions_to_account ON transactions (to_account_id)',
      'CREATE INDEX idx_transactions_category ON transactions (category_id)',
      'CREATE INDEX idx_transactions_type_date ON transactions (type, occurred_on)',
      '''
CREATE TABLE loans (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  kind           TEXT    NOT NULL CHECK (kind IN ('gave', 'took')),
  person_name    TEXT    NOT NULL CHECK (length(trim(person_name)) > 0),
  amount_minor   INTEGER NOT NULL CHECK (amount_minor > 0),
  currency_code  TEXT    NOT NULL DEFAULT 'QAR',
  account_id     INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id INTEGER NOT NULL UNIQUE
                 REFERENCES transactions (id) ON DELETE RESTRICT,
  occurred_on    TEXT    NOT NULL CHECK (
    occurred_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(occurred_on) IS NOT NULL
    AND date(occurred_on) = occurred_on
  ),
  due_on         TEXT    CHECK (
    due_on IS NULL
    OR (due_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(due_on) IS NOT NULL
        AND date(due_on) = due_on
        AND due_on >= occurred_on)
  ),
  note           TEXT,
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_loans_person ON loans (person_name)',
      'CREATE INDEX idx_loans_account ON loans (account_id)',
      'CREATE INDEX idx_loans_kind_due ON loans (kind, due_on)',
      '''
CREATE TABLE loan_payments (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  loan_id        INTEGER NOT NULL REFERENCES loans (id) ON DELETE RESTRICT,
  amount_minor   INTEGER NOT NULL CHECK (amount_minor > 0),
  account_id     INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id INTEGER NOT NULL UNIQUE
                 REFERENCES transactions (id) ON DELETE RESTRICT,
  paid_on        TEXT    NOT NULL CHECK (
    paid_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(paid_on) IS NOT NULL
    AND date(paid_on) = paid_on
  ),
  note           TEXT,
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_loan_payments_loan ON loan_payments (loan_id)',
      'CREATE INDEX idx_loan_payments_account ON loan_payments (account_id)',
      'CREATE INDEX idx_loan_payments_paid_on ON loan_payments (paid_on)',
    ],
  );

  // ---------------------------------------------------------------------
  // Version 12: foundation for five new modules (Cash milano first)
  //
  // This one migration creates the tables for ALL five modules that
  // follow (cash reconciliation, documents, bill calendar, salary
  // slips, barir hishab), so the database changes only once while
  // the screens arrive one module at a time. A table with no screen
  // yet is simply empty; backup already carries every table, so no
  // data can be lost between modules.
  //
  // TRANSACTIONS REBUILD (same pattern as v11): two new types,
  //   adjustment_in  : counted cash was MORE than the app balance
  //   adjustment_out : counted cash was LESS than the app balance
  // Balance queries count them like income/expense; reports,
  // budgets and category totals only ever count income/expense, so
  // a correction can never inflate earning or spending. Like loan
  // movements they have no category and no destination account.
  //
  // cash_reconciliations: one row = one cash count of one account.
  //   counted_minor     what was actually in hand (>= 0)
  //   app_balance_minor what the app said that day (may be negative)
  //   difference_minor  counted - app, enforced by CHECK, so the
  //                     three numbers can never disagree
  //   adjusted = 1      the balance was corrected to the counted
  //                     amount by exactly ONE linked adjustment
  //                     transaction (UNIQUE) of abs(difference);
  //                     a reason is then required (CHECK + app)
  //   adjusted = 0      record only: the balance did not change
  // Deleting a reconciliation deletes its adjustment transaction in
  // the same database transaction, reversing it exactly.
  //
  // documents / document_renewals: papers with expiry dates
  // (passport, QID, ...). A renewal keeps the old expiry as history.
  //
  // bills / bill_payments: regular bills (rent, internet, ...).
  //   amount_minor NULL = the amount varies (is_variable = 1); a
  //   fixed bill must name its amount. anchor_date is the first due
  //   date; frequency says how it repeats. One payment row per bill
  //   per period (UNIQUE bill_id + period_key: monthly 'YYYY-MM',
  //   yearly 'YYYY', weekly the due date 'YYYY-MM-DD'), and each
  //   payment owns exactly ONE expense transaction (UNIQUE), so a
  //   period can never be paid (or counted) twice.
  //
  // salary_slips / salary_deductions: one slip per period per job.
  //   expected_minor is what should come; actual_received_minor,
  //   received_on, account and the linked income transaction are
  //   filled only when the money really arrives (CHECKs keep
  //   expected/received honest). Deductions itemise the slip.
  //
  // home_entries / home_budgets: barir hishab, the home (BDT) book.
  //   It is its own book: amounts here never mix with QAR account
  //   balances. An income entry may link to the remittance that
  //   brought the money (UNIQUE: one remittance, one home entry),
  //   so sent-home money is counted once on each side.
  //
  // All links ON DELETE RESTRICT; dates must be REAL calendar
  // dates; periods must be real months. Money is integer minor
  // units everywhere, balances/totals are calculated, never stored
  // (the reconciliation snapshot numbers are the one deliberate
  // exception: they record what was counted and what the app said
  // THAT day, which cannot be recalculated later).
  //
  // SAFETY: existing transactions are copied aside, the table is
  // recreated, and every row is copied back with the SAME id, so
  // remittances, work receipts, recurring months and loans keep
  // pointing at the right transaction. defer_foreign_keys lets the
  // table be dropped for a moment; SQLite re-checks every link when
  // the migration finishes. If anything fails, the whole migration
  // is rolled back and your data stays as it was.
  // ---------------------------------------------------------------------
  static const Migration _v12 = Migration(
    version: 12,
    description:
        'Five modules foundation: Cash milano adjustments, documents, '
        'bills, salary slips, barir hishab tables',
    statements: [
      '''
PRAGMA defer_foreign_keys = ON
''',
      '''
CREATE TABLE transactions_v11_backup AS SELECT * FROM transactions
''',
      '''
DROP TABLE transactions
''',
      '''
CREATE TABLE transactions (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  type          TEXT    NOT NULL CHECK (
    type IN ('income', 'expense', 'transfer', 'loan_out', 'loan_in',
             'adjustment_in', 'adjustment_out')
  ),
  amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
  account_id    INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  to_account_id INTEGER REFERENCES accounts (id) ON DELETE RESTRICT,
  category_id   INTEGER REFERENCES categories (id) ON DELETE RESTRICT,
  occurred_on   TEXT    NOT NULL,
  note          TEXT,
  created_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    (type = 'transfer'
       AND to_account_id IS NOT NULL
       AND to_account_id <> account_id
       AND category_id IS NULL)
    OR
    (type IN ('income', 'expense')
       AND to_account_id IS NULL
       AND category_id IS NOT NULL)
    OR
    (type IN ('loan_out', 'loan_in', 'adjustment_in', 'adjustment_out')
       AND to_account_id IS NULL
       AND category_id IS NULL)
  )
)
''',
      '''
INSERT INTO transactions
  (id, type, amount_minor, account_id, to_account_id, category_id,
   occurred_on, note, created_at, updated_at)
SELECT
  id, type, amount_minor, account_id, to_account_id, category_id,
  occurred_on, note, created_at, updated_at
FROM transactions_v11_backup
''',
      '''
DROP TABLE transactions_v11_backup
''',
      'CREATE INDEX idx_transactions_date ON transactions (occurred_on)',
      'CREATE INDEX idx_transactions_account ON transactions (account_id)',
      'CREATE INDEX idx_transactions_to_account ON transactions (to_account_id)',
      'CREATE INDEX idx_transactions_category ON transactions (category_id)',
      'CREATE INDEX idx_transactions_type_date ON transactions (type, occurred_on)',
      '''
CREATE TABLE cash_reconciliations (
  id                INTEGER PRIMARY KEY AUTOINCREMENT,
  account_id        INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  counted_minor     INTEGER NOT NULL CHECK (counted_minor >= 0),
  app_balance_minor INTEGER NOT NULL,
  difference_minor  INTEGER NOT NULL,
  adjusted          INTEGER NOT NULL DEFAULT 0 CHECK (adjusted IN (0, 1)),
  transaction_id    INTEGER UNIQUE
                    REFERENCES transactions (id) ON DELETE RESTRICT,
  reason            TEXT,
  reconciled_on     TEXT    NOT NULL CHECK (
    reconciled_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(reconciled_on) IS NOT NULL
    AND date(reconciled_on) = reconciled_on
  ),
  created_at        TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at        TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (difference_minor = counted_minor - app_balance_minor),
  CHECK (
    (adjusted = 1 AND transaction_id IS NOT NULL AND difference_minor <> 0
       AND reason IS NOT NULL AND length(trim(reason)) > 0)
    OR
    (adjusted = 0 AND transaction_id IS NULL)
  )
)
''',
      'CREATE INDEX idx_cash_reconciliations_account '
          'ON cash_reconciliations (account_id)',
      'CREATE INDEX idx_cash_reconciliations_date '
          'ON cash_reconciliations (reconciled_on)',
      '''
CREATE TABLE documents (
  id               INTEGER PRIMARY KEY AUTOINCREMENT,
  title            TEXT    NOT NULL CHECK (length(trim(title)) > 0),
  type_code        TEXT    NOT NULL CHECK (length(trim(type_code)) > 0),
  type_label       TEXT,
  holder_name      TEXT    NOT NULL,
  document_number  TEXT,
  issued_on        TEXT    CHECK (
    issued_on IS NULL
    OR (issued_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(issued_on) IS NOT NULL
        AND date(issued_on) = issued_on)
  ),
  expiry_on        TEXT    CHECK (
    expiry_on IS NULL
    OR (expiry_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(expiry_on) IS NOT NULL
        AND date(expiry_on) = expiry_on)
  ),
  remind_days_before INTEGER NOT NULL DEFAULT 30 CHECK (
    remind_days_before >= 0 AND remind_days_before <= 365
  ),
  note             TEXT,
  created_at       TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at       TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (
    issued_on IS NULL OR expiry_on IS NULL OR expiry_on >= issued_on
  )
)
''',
      'CREATE INDEX idx_documents_expiry ON documents (expiry_on)',
      'CREATE INDEX idx_documents_type ON documents (type_code)',
      '''
CREATE TABLE document_renewals (
  id                 INTEGER PRIMARY KEY AUTOINCREMENT,
  document_id        INTEGER NOT NULL REFERENCES documents (id) ON DELETE RESTRICT,
  previous_expiry_on TEXT    CHECK (
    previous_expiry_on IS NULL
    OR (previous_expiry_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(previous_expiry_on) IS NOT NULL
        AND date(previous_expiry_on) = previous_expiry_on)
  ),
  new_expiry_on      TEXT    NOT NULL CHECK (
    new_expiry_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(new_expiry_on) IS NOT NULL
    AND date(new_expiry_on) = new_expiry_on
  ),
  renewed_on         TEXT    NOT NULL CHECK (
    renewed_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(renewed_on) IS NOT NULL
    AND date(renewed_on) = renewed_on
  ),
  note               TEXT,
  created_at         TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_document_renewals_document '
          'ON document_renewals (document_id)',
      '''
CREATE TABLE bills (
  id                 INTEGER PRIMARY KEY AUTOINCREMENT,
  name               TEXT    NOT NULL CHECK (length(trim(name)) > 0),
  amount_minor       INTEGER CHECK (amount_minor IS NULL OR amount_minor > 0),
  is_variable        INTEGER NOT NULL DEFAULT 0 CHECK (is_variable IN (0, 1)),
  account_id         INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  category_id        INTEGER NOT NULL REFERENCES categories (id) ON DELETE RESTRICT,
  frequency          TEXT    NOT NULL CHECK (
    frequency IN ('monthly', 'weekly', 'yearly')
  ),
  anchor_date        TEXT    NOT NULL CHECK (
    anchor_date GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(anchor_date) IS NOT NULL
    AND date(anchor_date) = anchor_date
  ),
  remind_days_before INTEGER NOT NULL DEFAULT 3 CHECK (
    remind_days_before >= 0 AND remind_days_before <= 30
  ),
  is_active          INTEGER NOT NULL DEFAULT 1 CHECK (is_active IN (0, 1)),
  note               TEXT,
  created_at         TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at         TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (is_variable = 1 OR amount_minor IS NOT NULL)
)
''',
      'CREATE INDEX idx_bills_account ON bills (account_id)',
      'CREATE INDEX idx_bills_category ON bills (category_id)',
      'CREATE INDEX idx_bills_active ON bills (is_active)',
      '''
CREATE TABLE bill_payments (
  id             INTEGER PRIMARY KEY AUTOINCREMENT,
  bill_id        INTEGER NOT NULL REFERENCES bills (id) ON DELETE RESTRICT,
  period_key     TEXT    NOT NULL CHECK (length(trim(period_key)) > 0),
  due_on         TEXT    NOT NULL CHECK (
    due_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(due_on) IS NOT NULL
    AND date(due_on) = due_on
  ),
  amount_minor   INTEGER NOT NULL CHECK (amount_minor > 0),
  account_id     INTEGER NOT NULL REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id INTEGER NOT NULL UNIQUE
                 REFERENCES transactions (id) ON DELETE RESTRICT,
  paid_on        TEXT    NOT NULL CHECK (
    paid_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(paid_on) IS NOT NULL
    AND date(paid_on) = paid_on
  ),
  note           TEXT,
  created_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at     TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (bill_id, period_key)
)
''',
      'CREATE INDEX idx_bill_payments_bill ON bill_payments (bill_id)',
      'CREATE INDEX idx_bill_payments_account ON bill_payments (account_id)',
      'CREATE INDEX idx_bill_payments_due_on ON bill_payments (due_on)',
      '''
CREATE TABLE salary_slips (
  id                    INTEGER PRIMARY KEY AUTOINCREMENT,
  period                TEXT    NOT NULL CHECK (
    (period GLOB '[0-9][0-9][0-9][0-9]-0[1-9]' OR period GLOB '[0-9][0-9][0-9][0-9]-1[0-2]')
    AND CAST(substr(period, 1, 4) AS INTEGER) BETWEEN 2000 AND 2100
  ),
  job_id                INTEGER REFERENCES work_jobs (id) ON DELETE RESTRICT,
  employer_name         TEXT    NOT NULL CHECK (length(trim(employer_name)) > 0),
  expected_minor        INTEGER NOT NULL CHECK (expected_minor >= 0),
  actual_received_minor INTEGER CHECK (
    actual_received_minor IS NULL OR actual_received_minor >= 0
  ),
  received_on           TEXT    CHECK (
    received_on IS NULL
    OR (received_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
        AND date(received_on) IS NOT NULL
        AND date(received_on) = received_on)
  ),
  account_id            INTEGER REFERENCES accounts (id) ON DELETE RESTRICT,
  transaction_id        INTEGER UNIQUE
                        REFERENCES transactions (id) ON DELETE RESTRICT,
  status                TEXT    NOT NULL DEFAULT 'expected' CHECK (
    status IN ('expected', 'received')
  ),
  note                  TEXT,
  created_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at            TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (period, job_id),
  CHECK (
    (status = 'received'
       AND actual_received_minor IS NOT NULL
       AND received_on IS NOT NULL)
    OR
    (status = 'expected'
       AND actual_received_minor IS NULL
       AND received_on IS NULL
       AND transaction_id IS NULL)
  ),
  CHECK (
    transaction_id IS NULL
    OR (account_id IS NOT NULL AND status = 'received')
  )
)
''',
      'CREATE INDEX idx_salary_slips_period ON salary_slips (period)',
      'CREATE INDEX idx_salary_slips_job ON salary_slips (job_id)',
      'CREATE INDEX idx_salary_slips_account ON salary_slips (account_id)',
      '''
CREATE TABLE salary_deductions (
  id           INTEGER PRIMARY KEY AUTOINCREMENT,
  slip_id      INTEGER NOT NULL REFERENCES salary_slips (id) ON DELETE RESTRICT,
  name         TEXT    NOT NULL CHECK (length(trim(name)) > 0),
  amount_minor INTEGER NOT NULL CHECK (amount_minor > 0),
  sort_order   INTEGER NOT NULL DEFAULT 0,
  created_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at   TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
)
''',
      'CREATE INDEX idx_salary_deductions_slip ON salary_deductions (slip_id)',
      '''
CREATE TABLE home_entries (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  kind          TEXT    NOT NULL CHECK (kind IN ('income', 'expense', 'opening')),
  category_code TEXT    NOT NULL CHECK (length(trim(category_code)) > 0),
  member_name   TEXT    NOT NULL,
  amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
  occurred_on   TEXT    NOT NULL CHECK (
    occurred_on GLOB '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'
    AND date(occurred_on) IS NOT NULL
    AND date(occurred_on) = occurred_on
  ),
  note          TEXT,
  remittance_id INTEGER UNIQUE REFERENCES remittances (id) ON DELETE RESTRICT,
  created_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  CHECK (remittance_id IS NULL OR kind = 'income')
)
''',
      'CREATE INDEX idx_home_entries_occurred_on ON home_entries (occurred_on)',
      'CREATE INDEX idx_home_entries_kind_date '
          'ON home_entries (kind, occurred_on)',
      '''
CREATE TABLE home_budgets (
  id            INTEGER PRIMARY KEY AUTOINCREMENT,
  category_code TEXT    NOT NULL CHECK (length(trim(category_code)) > 0),
  month         TEXT    NOT NULL CHECK (
    (month GLOB '[0-9][0-9][0-9][0-9]-0[1-9]' OR month GLOB '[0-9][0-9][0-9][0-9]-1[0-2]')
    AND CAST(substr(month, 1, 4) AS INTEGER) BETWEEN 2000 AND 2100
  ),
  amount_minor  INTEGER NOT NULL CHECK (amount_minor > 0),
  created_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at    TEXT    NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE (category_code, month)
)
''',
      'CREATE INDEX idx_home_budgets_month ON home_budgets (month)',
    ],
  );
}
