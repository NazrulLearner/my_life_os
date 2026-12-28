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
    4: _checkSavingsV4,
    5: _checkRemittancesV5,
    6: _checkTasksV6,
    7: _checkWorkV7,
    8: _checkRecurringV8,
    9: _checkWorkJobsV9,
    10: _checkTaskRepeatV10,
    11: _checkLoansV11,
    12: _checkFiveModulesV12,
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
    final nameIgnoresCase = RegExp(r'\bNAME\s+TEXT\b[^,]*\bCOLLATE\s+NOCASE')
        .hasMatch(sql);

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
    final onlyRealMonths = sql.contains('-0[1-9]') && sql.contains('-1[0-2]');
    final positiveAmount = RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(sql);
    final onePerMonth = RegExp(r'UNIQUE\s*\(\s*CATEGORY_ID\s*,\s*MONTH\s*\)')
        .hasMatch(sql);

    return onlyRealMonths && positiveAmount && onePerMonth;
  }

  /// Migration v4 promise (takes the two CREATE TABLE texts so it can be
  /// tested without a database):
  ///  - goal names ignore upper/lower case and cannot be empty,
  ///  - a goal target is above zero and its date must be a real date,
  ///  - an allocation is never zero and its date must be a real date.
  /// ("real date" needs the IS NOT NULL part: SQLite's date() gives NULL for
  /// 2026-13-01, and a CHECK that gives NULL would wrongly pass.)
  static bool isSavingsV4Shape(String goalsSql, String allocationsSql) {
    String clean(String sql) =>
        sql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final goals = clean(goalsSql);
    final allocations = clean(allocationsSql);

    final goalsOk =
        RegExp(r'\bNAME\s+TEXT\b[^,]*\bCOLLATE\s+NOCASE').hasMatch(goals) &&
        RegExp(r'TARGET_MINOR\s*>\s*0').hasMatch(goals) &&
        RegExp(r'DATE\s*\(\s*TARGET_DATE\s*\)\s+IS\s+NOT\s+NULL')
            .hasMatch(goals) &&
        RegExp(r'DATE\s*\(\s*TARGET_DATE\s*\)\s*=\s*TARGET_DATE')
            .hasMatch(goals);
    final allocationsOk =
        RegExp(r'AMOUNT_MINOR\s*<>\s*0').hasMatch(allocations) &&
        RegExp(r'DATE\s*\(\s*OCCURRED_ON\s*\)\s+IS\s+NOT\s+NULL')
            .hasMatch(allocations) &&
        RegExp(r'DATE\s*\(\s*OCCURRED_ON\s*\)\s*=\s*OCCURRED_ON')
            .hasMatch(allocations);
    return goalsOk && allocationsOk;
  }

  /// Migration v5 promise (takes the CREATE TABLE text so it can be
  /// tested without a database):
  ///  - sent and received amounts are above zero, the fee is never
  ///    negative, and the exchange rate (micro-units) is above zero,
  ///  - method and status only allow their fixed codes,
  ///  - sent/received dates must be real dates, received not before sent,
  ///  - the linked transaction is UNIQUE (one expense per remittance).
  static bool isRemittancesV5Shape(String createTableSql) {
    final sql = createTableSql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    return RegExp(r'AMOUNT_SENT_MINOR\s*>\s*0').hasMatch(sql) &&
        RegExp(r'FEE_MINOR\s*>=\s*0').hasMatch(sql) &&
        RegExp(r'EXCHANGE_RATE_MICRO\s*>\s*0').hasMatch(sql) &&
        RegExp(r'AMOUNT_RECEIVED_MINOR\s*>\s*0').hasMatch(sql) &&
        sql.contains("'MOBILE_BANKING'") &&
        sql.contains("'EXCHANGE_HOUSE'") &&
        RegExp(r"STATUS\s+IN\s*\(\s*'SENT'\s*,\s*'RECEIVED'\s*\)")
            .hasMatch(sql) &&
        RegExp(r'DATE\s*\(\s*SENT_ON\s*\)\s+IS\s+NOT\s+NULL').hasMatch(sql) &&
        RegExp(r'DATE\s*\(\s*SENT_ON\s*\)\s*=\s*SENT_ON').hasMatch(sql) &&
        RegExp(r'RECEIVED_ON\s*>=\s*SENT_ON').hasMatch(sql) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+UNIQUE').hasMatch(sql);
  }

  /// Migration v6 promise (takes the CREATE TABLE text so it can be
  /// tested without a database):
  ///  - title cannot be empty, priority only allows its fixed codes,
  ///  - due date must be a real date, due time a real 'HH:MM' time,
  ///  - a reminder needs both a due date and a due time, and its offset
  ///    is one of the fixed choices,
  ///  - is_done and completed_at must agree.
  static bool isTasksV6Shape(String createTableSql) {
    final sql = createTableSql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    return RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*TITLE\s*\)\s*\)\s*>\s*0')
            .hasMatch(sql) &&
        RegExp(r"PRIORITY\s+IN\s*\(\s*'LOW'\s*,\s*'NORMAL'\s*,\s*'HIGH'\s*\)")
            .hasMatch(sql) &&
        RegExp(r'DATE\s*\(\s*DUE_DATE\s*\)\s+IS\s+NOT\s+NULL').hasMatch(sql) &&
        RegExp(r'DATE\s*\(\s*DUE_DATE\s*\)\s*=\s*DUE_DATE').hasMatch(sql) &&
        sql.contains("'[0-1][0-9]:[0-5][0-9]'") &&
        sql.contains("'2[0-3]:[0-5][0-9]'") &&
        RegExp(
          r'REMINDER_MINUTES_BEFORE\s+IN\s*\(\s*0\s*,\s*15\s*,\s*60\s*,\s*1440\s*\)',
        ).hasMatch(sql) &&
        RegExp(r'DUE_DATE\s+IS\s+NOT\s+NULL\s+AND\s+DUE_TIME\s+IS\s+NOT\s+NULL')
            .hasMatch(sql) &&
        RegExp(r'IS_DONE\s*=\s*1\s+AND\s+COMPLETED_AT\s+IS\s+NOT\s+NULL')
            .hasMatch(sql);
  }

  /// Migration v7 promise (takes the two CREATE TABLE texts so it can
  /// be tested without a database):
  ///  - kind only allows duty/extra, work date must be a real date,
  ///  - minutes and money are never negative, received never exceeds
  ///    a known promised amount,
  ///  - an extra job always names the work and the person,
  ///  - a receipt amount is above zero, its date is real, its linked
  ///    income transaction is UNIQUE, and account/transaction agree.
  /// (The one-duty-per-date partial index is checked in [_checkWorkV7].)
  static bool isWorkV7Shape(String entriesSql, String receiptsSql) {
    String clean(String sql) =>
        sql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final entries = clean(entriesSql);
    final receipts = clean(receiptsSql);
    final entriesOk =
        RegExp(r"KIND\s+IN\s*\(\s*'DUTY'\s*,\s*'EXTRA'\s*\)")
            .hasMatch(entries) &&
        RegExp(r'DATE\s*\(\s*WORK_DATE\s*\)\s+IS\s+NOT\s+NULL')
            .hasMatch(entries) &&
        RegExp(r'DATE\s*\(\s*WORK_DATE\s*\)\s*=\s*WORK_DATE')
            .hasMatch(entries) &&
        RegExp(r'BASIC_MINUTES\s*>=\s*0').hasMatch(entries) &&
        RegExp(r'OVERTIME_MINUTES\s*>=\s*0').hasMatch(entries) &&
        RegExp(r'RECEIVED_MINOR\s*>=\s*0').hasMatch(entries) &&
        RegExp(r'RECEIVED_MINOR\s*<=\s*PROMISED_MINOR').hasMatch(entries) &&
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*TITLE\s*\)\s*\)\s*>\s*0')
            .hasMatch(entries) &&
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*PERSON_NAME\s*\)\s*\)\s*>\s*0')
            .hasMatch(entries);
    final receiptsOk =
        RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(receipts) &&
        RegExp(r'DATE\s*\(\s*RECEIVED_ON\s*\)\s+IS\s+NOT\s+NULL')
            .hasMatch(receipts) &&
        RegExp(r'DATE\s*\(\s*RECEIVED_ON\s*\)\s*=\s*RECEIVED_ON')
            .hasMatch(receipts) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+UNIQUE').hasMatch(receipts) &&
        RegExp(r'ACCOUNT_ID\s+IS\s+NULL\s+AND\s+TRANSACTION_ID\s+IS\s+NULL')
            .hasMatch(receipts);
    return entriesOk && receiptsOk;
  }

  /// Migration v8 promise (takes the two CREATE TABLE texts so it can
  /// be tested without a database):
  ///  - kind only allows income/expense, title cannot be empty,
  ///  - the amount may be NULL (varies) but never zero or negative,
  ///    the day may be NULL (any day this month) but only 1..31,
  ///  - a period is a real month, one occurrence per rule per period,
  ///  - confirmed always links exactly one transaction (UNIQUE) and
  ///    pending/skipped never do, so a month can never post twice.
  static bool isRecurringV8Shape(String rulesSql, String occurrencesSql) {
    String clean(String sql) =>
        sql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final rules = clean(rulesSql);
    final occurrences = clean(occurrencesSql);
    final rulesOk =
        RegExp(r"KIND\s+IN\s*\(\s*'INCOME'\s*,\s*'EXPENSE'\s*\)")
            .hasMatch(rules) &&
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*TITLE\s*\)\s*\)\s*>\s*0')
            .hasMatch(rules) &&
        RegExp(r'AMOUNT_MINOR\s+IS\s+NULL\s+OR\s+AMOUNT_MINOR\s*>\s*0')
            .hasMatch(rules) &&
        RegExp(r'DAY_OF_MONTH\s*>=\s*1\s+AND\s+DAY_OF_MONTH\s*<=\s*31')
            .hasMatch(rules) &&
        RegExp(r'REMIND_DAYS_BEFORE\s*>=\s*0').hasMatch(rules) &&
        RegExp(r'IS_ACTIVE\s+IN\s*\(\s*0\s*,\s*1\s*\)').hasMatch(rules);
    final occurrencesOk =
        occurrences.contains('-0[1-9]') &&
        occurrences.contains('-1[0-2]') &&
        RegExp(
          r"STATUS\s+IN\s*\(\s*'PENDING'\s*,\s*'CONFIRMED'\s*,\s*'SKIPPED'\s*\)",
        ).hasMatch(occurrences) &&
        RegExp(r'UNIQUE\s*\(\s*RULE_ID\s*,\s*PERIOD\s*\)')
            .hasMatch(occurrences) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+UNIQUE').hasMatch(occurrences) &&
        RegExp(
          r"STATUS\s*=\s*'CONFIRMED'\s+AND\s+TRANSACTION_ID\s+IS\s+NOT\s+NULL",
        ).hasMatch(occurrences) &&
        RegExp(r'DATE\s*\(\s*SNOOZED_UNTIL\s*\)\s+IS\s+NOT\s+NULL')
            .hasMatch(occurrences);
    return rulesOk && occurrencesOk;
  }

  /// Migration v9 promise (takes the two CREATE TABLE texts):
  ///  - company cannot be empty; pay type/schedule only fixed codes,
  ///  - rates may be NULL (unknown) but never zero/negative,
  ///  - pay_day fits its schedule (weekday 1-7, month day 1-31,
  ///    unused otherwise), start/end are real dates, end >= start,
  ///  - work_entries links to work_jobs with ON DELETE RESTRICT.
  static bool isWorkJobsV9Shape(String jobsSql, String entriesSql) {
    String clean(String sql) =>
        sql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final jobs = clean(jobsSql);
    final entries = clean(entriesSql);
    final jobsOk =
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*COMPANY\s*\)\s*\)\s*>\s*0')
            .hasMatch(jobs) &&
        jobs.contains("'HOURLY'") &&
        jobs.contains("'MONTHLY'") &&
        jobs.contains("'EVERY_15_DAYS'") &&
        jobs.contains("'MONTHLY_DATE'") &&
        RegExp(r'RATE_MINOR\s+IS\s+NULL\s+OR\s+RATE_MINOR\s*>\s*0')
            .hasMatch(jobs) &&
        RegExp(r'OVERTIME_RATE_MINOR\s*>\s*0').hasMatch(jobs) &&
        RegExp(r'PAY_DAY\s*>=\s*1\s+AND\s+PAY_DAY\s*<=\s*7').hasMatch(jobs) &&
        RegExp(r'PAY_DAY\s*>=\s*1\s+AND\s+PAY_DAY\s*<=\s*31').hasMatch(jobs) &&
        RegExp(r'DATE\s*\(\s*START_DATE\s*\)\s*=\s*START_DATE')
            .hasMatch(jobs) &&
        RegExp(r'END_DATE\s*>=\s*START_DATE').hasMatch(jobs) &&
        RegExp(r'IS_ACTIVE\s+IN\s*\(\s*0\s*,\s*1\s*\)').hasMatch(jobs);
    final entriesOk = RegExp(
      r'JOB_ID\s+INTEGER\s+REFERENCES\s+WORK_JOBS\s*\(\s*ID\s*\)'
      r'\s+ON\s+DELETE\s+RESTRICT',
    ).hasMatch(entries);
    return jobsOk && entriesOk;
  }

  static Future<void> _checkWorkJobsV9(Database db) async {
    final jobs = await _tableSql(db, 'work_jobs');
    final entries = await _tableSql(db, 'work_entries');
    if (jobs == null || entries == null) {
      throw const MigrationCheckException(9, 'the work jobs table is missing');
    }
    if (!isWorkJobsV9Shape(jobs, entries)) {
      throw const MigrationCheckException(
        9,
        'the work jobs table does not have the expected structure',
      );
    }
  }

  static Future<void> _checkRecurringV8(Database db) async {
    final rules = await _tableSql(db, 'recurring_rules');
    final occurrences = await _tableSql(db, 'recurring_occurrences');
    if (rules == null || occurrences == null) {
      throw const MigrationCheckException(8, 'a recurring table is missing');
    }
    if (!isRecurringV8Shape(rules, occurrences)) {
      throw const MigrationCheckException(
        8,
        'the recurring tables do not have the expected structure',
      );
    }
  }

  static Future<void> _checkWorkV7(Database db) async {
    final entries = await _tableSql(db, 'work_entries');
    final receipts = await _tableSql(db, 'work_receipts');
    if (entries == null || receipts == null) {
      throw const MigrationCheckException(7, 'a work table is missing');
    }
    if (!isWorkV7Shape(entries, receipts)) {
      throw const MigrationCheckException(
        7,
        'the work tables do not have the expected structure',
      );
    }
    final indexRows = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type = 'index' "
      "AND name = 'idx_work_entries_one_duty_per_date'",
    );
    final indexSql = indexRows.isEmpty
        ? null
        : indexRows.first['sql'] as String?;
    final clean = (indexSql ?? '').toUpperCase().replaceAll(
      RegExp(r'\s+'),
      ' ',
    );
    if (!clean.contains('UNIQUE') || !clean.contains("KIND = 'DUTY'")) {
      throw const MigrationCheckException(
        7,
        'the one-duty-per-date rule is missing',
      );
    }
  }

  static Future<void> _checkTasksV6(Database db) async {
    final sql = await _tableSql(db, 'tasks');
    if (sql == null) {
      throw const MigrationCheckException(6, 'the tasks table is missing');
    }
    if (!isTasksV6Shape(sql)) {
      throw const MigrationCheckException(
        6,
        'the tasks table does not have the expected structure',
      );
    }
  }

  static Future<void> _checkRemittancesV5(Database db) async {
    final sql = await _tableSql(db, 'remittances');
    if (sql == null) {
      throw const MigrationCheckException(
        5,
        'the remittances table is missing',
      );
    }
    if (!isRemittancesV5Shape(sql)) {
      throw const MigrationCheckException(
        5,
        'the remittances table does not have the expected structure',
      );
    }
  }

  static Future<void> _checkSavingsV4(Database db) async {
    final goals = await _tableSql(db, 'savings_goals');
    final allocations = await _tableSql(db, 'savings_allocations');
    if (goals == null || allocations == null) {
      throw const MigrationCheckException(4, 'a savings table is missing');
    }
    if (!isSavingsV4Shape(goals, allocations)) {
      throw const MigrationCheckException(
        4,
        'the savings tables do not have the expected structure',
      );
    }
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

  /// Migration v10 promise (takes the tasks CREATE TABLE text; added
  /// columns appear in it after ALTER TABLE): repeat kinds are the
  /// fixed list, interval/anchor/occurrence ranges hold, the until
  /// date is a real date, reminder_daily is a 0/1 flag.
  static bool isTaskRepeatV10Shape(String tasksSql) {
    final sql = tasksSql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    return sql.contains("'DAILY'") &&
        sql.contains("'WEEKLY'") &&
        sql.contains("'MONTHLY'") &&
        sql.contains("'YEARLY'") &&
        RegExp(r'REPEAT_INTERVAL\s*>=\s*1').hasMatch(sql) &&
        RegExp(r'DATE\s*\(\s*REPEAT_UNTIL_DATE\s*\)\s*=\s*REPEAT_UNTIL_DATE')
            .hasMatch(sql) &&
        RegExp(r'REPEAT_MAX_COUNT\s*>=\s*1').hasMatch(sql) &&
        RegExp(r'REPEAT_ANCHOR_DAY\s*<=\s*31').hasMatch(sql) &&
        RegExp(r'OCCURRENCE_NUMBER\s*>=\s*1').hasMatch(sql) &&
        RegExp(r'REMINDER_DAILY\s+IN\s*\(\s*0\s*,\s*1\s*\)').hasMatch(sql);
  }

  static Future<void> _checkTaskRepeatV10(Database db) async {
    final sql = await _tableSql(db, 'tasks');
    if (sql == null || !isTaskRepeatV10Shape(sql)) {
      throw const MigrationCheckException(
        10,
        'the tasks table does not have the repeat structure',
      );
    }
  }

  /// Migration v11 promise (takes the three CREATE TABLE texts):
  ///  - transactions allow loan_out/loan_in, and a loan movement
  ///    never has a category or a destination account,
  ///  - a loan kind is gave/took, the person cannot be empty, the
  ///    amount is above zero, dates are real, due is not before the
  ///    loan date, and its transaction link is UNIQUE,
  ///  - a payment amount is above zero, its date is real, and its
  ///    transaction link is UNIQUE.
  static bool isLoansV11Shape(
    String transactionsSql,
    String loansSql,
    String paymentsSql,
  ) {
    String clean(String sql) =>
        sql.toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final transactions = clean(transactionsSql);
    final loans = clean(loansSql);
    final payments = clean(paymentsSql);
    final transactionsOk =
        transactions.contains("'LOAN_OUT'") &&
        transactions.contains("'LOAN_IN'") &&
        RegExp(
          r"TYPE\s+IN\s*\([^)]*'LOAN_OUT'[^)]*'LOAN_IN'[^)]*\)"
          r"\s+AND\s+TO_ACCOUNT_ID\s+IS\s+NULL"
          r"\s+AND\s+CATEGORY_ID\s+IS\s+NULL",
        ).hasMatch(transactions);
    final loansOk =
        RegExp(r"KIND\s+IN\s*\(\s*'GAVE'\s*,\s*'TOOK'\s*\)").hasMatch(loans) &&
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*PERSON_NAME\s*\)\s*\)\s*>\s*0')
            .hasMatch(loans) &&
        RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(loans) &&
        RegExp(r'DATE\s*\(\s*OCCURRED_ON\s*\)\s*=\s*OCCURRED_ON')
            .hasMatch(loans) &&
        RegExp(r'DUE_ON\s*>=\s*OCCURRED_ON').hasMatch(loans) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+NOT\s+NULL\s+UNIQUE')
            .hasMatch(loans);
    final paymentsOk =
        RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(payments) &&
        RegExp(r'DATE\s*\(\s*PAID_ON\s*\)\s*=\s*PAID_ON').hasMatch(payments) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+NOT\s+NULL\s+UNIQUE')
            .hasMatch(payments) &&
        RegExp(r'LOAN_ID\s+INTEGER\s+NOT\s+NULL\s+REFERENCES\s+LOANS')
            .hasMatch(payments);
    return transactionsOk && loansOk && paymentsOk;
  }

  static Future<void> _checkLoansV11(Database db) async {
    final transactions = await _tableSql(db, 'transactions');
    final loans = await _tableSql(db, 'loans');
    final payments = await _tableSql(db, 'loan_payments');
    if (transactions == null || loans == null || payments == null) {
      throw const MigrationCheckException(11, 'a Dena-Paona table is missing');
    }
    if (!isLoansV11Shape(transactions, loans, payments)) {
      throw const MigrationCheckException(
        11,
        'the Dena-Paona tables do not have the expected structure',
      );
    }
  }

  /// Migration v12 promise (takes the CREATE TABLE texts by table
  /// name, so it can be tested without a database):
  ///  - transactions allow adjustment_in/adjustment_out, and an
  ///    adjustment never has a category or a destination account,
  ///  - a cash reconciliation's difference is counted minus app
  ///    balance, adjusted always links exactly one transaction
  ///    (UNIQUE) with a reason, record-only never links one,
  ///  - documents keep real dates, expiry not before issue, and a
  ///    renewal links to its document,
  ///  - a fixed bill names its amount, frequency is a fixed code,
  ///    and a bill period can be paid only once (UNIQUE),
  ///  - a salary slip is expected or received honestly (received
  ///    names the actual amount and date; a linked income needs an
  ///    account), one slip per period per job,
  ///  - home entries are income/expense/opening, a remittance link
  ///    is UNIQUE and income-only, one home budget per category
  ///    per month.
  static bool isFiveModulesV12Shape(Map<String, String> tables) {
    String clean(String? sql) =>
        (sql ?? '').toUpperCase().replaceAll(RegExp(r'\s+'), ' ');
    final transactions = clean(tables['transactions']);
    final cash = clean(tables['cash_reconciliations']);
    final documents = clean(tables['documents']);
    final renewals = clean(tables['document_renewals']);
    final bills = clean(tables['bills']);
    final billPayments = clean(tables['bill_payments']);
    final slips = clean(tables['salary_slips']);
    final deductions = clean(tables['salary_deductions']);
    final homeEntries = clean(tables['home_entries']);
    final homeBudgets = clean(tables['home_budgets']);

    final transactionsOk =
        transactions.contains("'ADJUSTMENT_IN'") &&
        transactions.contains("'ADJUSTMENT_OUT'") &&
        RegExp(
          r"TYPE\s+IN\s*\([^)]*'ADJUSTMENT_IN'[^)]*'ADJUSTMENT_OUT'[^)]*\)"
          r"\s+AND\s+TO_ACCOUNT_ID\s+IS\s+NULL"
          r"\s+AND\s+CATEGORY_ID\s+IS\s+NULL",
        ).hasMatch(transactions);
    final cashOk =
        RegExp(r'COUNTED_MINOR\s*>=\s*0').hasMatch(cash) &&
        RegExp(r'DIFFERENCE_MINOR\s*=\s*COUNTED_MINOR\s*-\s*APP_BALANCE_MINOR')
            .hasMatch(cash) &&
        RegExp(r'ADJUSTED\s+IN\s*\(\s*0\s*,\s*1\s*\)').hasMatch(cash) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+UNIQUE').hasMatch(cash) &&
        RegExp(
          r'ADJUSTED\s*=\s*1\s+AND\s+TRANSACTION_ID\s+IS\s+NOT\s+NULL'
          r'\s+AND\s+DIFFERENCE_MINOR\s*<>\s*0',
        ).hasMatch(cash) &&
        RegExp(r'ADJUSTED\s*=\s*0\s+AND\s+TRANSACTION_ID\s+IS\s+NULL')
            .hasMatch(cash) &&
        RegExp(r'DATE\s*\(\s*RECONCILED_ON\s*\)\s*=\s*RECONCILED_ON')
            .hasMatch(cash);
    final documentsOk =
        RegExp(r'LENGTH\s*\(\s*TRIM\s*\(\s*TITLE\s*\)\s*\)\s*>\s*0')
            .hasMatch(documents) &&
        RegExp(r'DATE\s*\(\s*EXPIRY_ON\s*\)\s*=\s*EXPIRY_ON')
            .hasMatch(documents) &&
        RegExp(r'EXPIRY_ON\s*>=\s*ISSUED_ON').hasMatch(documents) &&
        RegExp(r'REMIND_DAYS_BEFORE\s*<=\s*365').hasMatch(documents) &&
        RegExp(r'DOCUMENT_ID\s+INTEGER\s+NOT\s+NULL\s+REFERENCES\s+DOCUMENTS')
            .hasMatch(renewals) &&
        RegExp(r'DATE\s*\(\s*NEW_EXPIRY_ON\s*\)\s*=\s*NEW_EXPIRY_ON')
            .hasMatch(renewals);
    final billsOk =
        bills.contains("'MONTHLY'") &&
        bills.contains("'WEEKLY'") &&
        bills.contains("'YEARLY'") &&
        RegExp(r'IS_VARIABLE\s*=\s*1\s+OR\s+AMOUNT_MINOR\s+IS\s+NOT\s+NULL')
            .hasMatch(bills) &&
        RegExp(r'DATE\s*\(\s*ANCHOR_DATE\s*\)\s*=\s*ANCHOR_DATE')
            .hasMatch(bills) &&
        RegExp(r'UNIQUE\s*\(\s*BILL_ID\s*,\s*PERIOD_KEY\s*\)')
            .hasMatch(billPayments) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+NOT\s+NULL\s+UNIQUE')
            .hasMatch(billPayments) &&
        RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(billPayments);
    final slipsOk =
        slips.contains('-0[1-9]') &&
        slips.contains('-1[0-2]') &&
        RegExp(r"STATUS\s+IN\s*\(\s*'EXPECTED'\s*,\s*'RECEIVED'\s*\)")
            .hasMatch(slips) &&
        RegExp(r'UNIQUE\s*\(\s*PERIOD\s*,\s*JOB_ID\s*\)').hasMatch(slips) &&
        RegExp(
          r"STATUS\s*=\s*'RECEIVED'\s+AND\s+ACTUAL_RECEIVED_MINOR"
          r'\s+IS\s+NOT\s+NULL\s+AND\s+RECEIVED_ON\s+IS\s+NOT\s+NULL',
        ).hasMatch(slips) &&
        RegExp(r'TRANSACTION_ID\s+INTEGER\s+UNIQUE').hasMatch(slips) &&
        RegExp(r'SLIP_ID\s+INTEGER\s+NOT\s+NULL\s+REFERENCES\s+SALARY_SLIPS')
            .hasMatch(deductions) &&
        RegExp(r'AMOUNT_MINOR\s*>\s*0').hasMatch(deductions);
    final homeOk =
        RegExp(
          r"KIND\s+IN\s*\(\s*'INCOME'\s*,\s*'EXPENSE'\s*,\s*'OPENING'\s*\)",
        ).hasMatch(homeEntries) &&
        RegExp(r'REMITTANCE_ID\s+INTEGER\s+UNIQUE').hasMatch(homeEntries) &&
        RegExp(r"REMITTANCE_ID\s+IS\s+NULL\s+OR\s+KIND\s*=\s*'INCOME'")
            .hasMatch(homeEntries) &&
        RegExp(r'UNIQUE\s*\(\s*CATEGORY_CODE\s*,\s*MONTH\s*\)')
            .hasMatch(homeBudgets) &&
        homeBudgets.contains('-0[1-9]') &&
        homeBudgets.contains('-1[0-2]');
    return transactionsOk &&
        cashOk &&
        documentsOk &&
        billsOk &&
        slipsOk &&
        homeOk;
  }

  static Future<void> _checkFiveModulesV12(Database db) async {
    const names = [
      'transactions',
      'cash_reconciliations',
      'documents',
      'document_renewals',
      'bills',
      'bill_payments',
      'salary_slips',
      'salary_deductions',
      'home_entries',
      'home_budgets',
    ];
    final tables = <String, String>{};
    for (final name in names) {
      final sql = await _tableSql(db, name);
      if (sql == null) {
        throw const MigrationCheckException(
          12,
          'a five-modules table is missing',
        );
      }
      tables[name] = sql;
    }
    if (!isFiveModulesV12Shape(tables)) {
      throw const MigrationCheckException(
        12,
        'the five-modules tables do not have the expected structure',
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
