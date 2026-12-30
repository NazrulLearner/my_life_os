import 'dart:convert';

import '../../settings/domain/savings_reminder_settings.dart';

/// A backup file could not be used. The message is safe to show to the
/// person: it explains the problem in plain words.
class BackupException implements Exception {
  const BackupException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One parsed, checked backup file, ready to restore.
///
/// The JSON shape is:
/// ```json
/// {
///   "app": "My Life OS",
///   "backup_format_version": 1,
///   "exported_at": "2026-12-20T06:30:00.000Z",
///   "database_schema_version": 9,
///   "tables": {
///     "accounts": [ {"id": 1, "name": "Cash", ...} ],
///     ...
///   }
/// }
/// ```
///
/// Nothing in the file is ever run as SQL. Table and column names are
/// checked against the fixed lists in [BackupFile], and every value must be
/// a plain number, text, or null.
class BackupData {
  const BackupData({
    required this.exportedAt,
    required this.databaseSchemaVersion,
    required this.tables,
  });

  final DateTime exportedAt;
  final int databaseSchemaVersion;

  /// Table name -> rows. A table missing here (a backup made by an older
  /// version of the app, before that table existed) restores as empty.
  final Map<String, List<Map<String, Object?>>> tables;

  int get totalRows => tables.values.fold(0, (sum, rows) => sum + rows.length);
}

/// Reading, writing, and checking backup files.
///
/// This file has no Flutter or database code in it, so it can be tested
/// with plain unit tests.
class BackupFile {
  BackupFile._();

  static const String appName = 'My Life OS';

  /// Bump this only if the JSON shape itself changes in a way old code
  /// could not read. New database tables do NOT need a bump: older backups
  /// simply will not have them.
  static const int formatVersion = 1;

  /// Every user-data table, in the order rows must be put back so that
  /// links between tables (for example a transaction pointing at an
  /// account) always point at a row that already exists.
  ///
  /// `schema_migrations` is deliberately NOT here: it describes the app's
  /// own database structure, not the person's data, and restoring it could
  /// make the app believe migrations ran that never did.
  ///
  /// WHEN YOU ADD A TABLE in a new migration, add it here too (with its
  /// columns below), or backups will silently miss it.
  static const List<String> tablesInRestoreOrder = [
    'app_settings',
    'accounts',
    'categories',
    'transactions',
    'budgets',
    'savings_goals',
    'savings_allocations',
    // After transactions: a remittance links to its expense transaction.
    // A backup made before schema v5 has no remittances table and
    // restores with this table empty.
    'remittances',
    // Planner tasks link to nothing else. A backup made before schema
    // v6 has no tasks table and restores with this table empty.
    'tasks',
    // Job profiles first (schema v9; entries link to them), then
    // work entries, then their receipts (a receipt links to its
    // entry and to its income transaction). A backup made before
    // schema v7 has no work tables; before v9 it has entries with
    // no job link. Both restore with jobs empty.
    'work_jobs',
    'work_entries',
    'work_receipts',
    // Recurring rules (link to an account and a category), then their
    // months (a confirmed month links to its transaction). A backup
    // made before schema v8 has neither table and restores with both
    // empty.
    'recurring_rules',
    'recurring_occurrences',
    // Dena-Paona loans (link to an account and their transaction),
    // then their payments (link to the loan, an account and their
    // transaction). A backup made before schema v11 has neither
    // table and restores with both empty.
    'loans',
    'loan_payments',
    // Five-modules tables (schema v12), each after what it links to:
    // a cash reconciliation links to its account and adjustment
    // transaction; a document renewal to its document; a bill to an
    // account and category, its payments to the bill, an account
    // and their expense; a salary slip to a job, an account and its
    // income, its deductions to the slip; a home entry may link to
    // the remittance that brought the money. A backup made before
    // schema v12 has none of these and restores with them empty.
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

  /// Tables every real backup must contain. They have existed since
  /// database version 1, so a file without them is not one of our backups
  /// (or is damaged), and restoring it would wipe the person's data.
  static const List<String> requiredTables = [
    'app_settings',
    'accounts',
    'categories',
    'transactions',
  ];

  /// The only columns a backup may set, per table. Anything else is
  /// refused, so a hand-edited or foreign file cannot smuggle in columns
  /// the app does not expect.
  static const Map<String, List<String>> allowedColumns = {
    'app_settings': ['key', 'value', 'updated_at'],
    'accounts': [
      'id',
      'name',
      'type',
      'currency_code',
      'opening_balance_minor',
      'is_archived',
      'created_at',
      'updated_at',
    ],
    'categories': ['id', 'name', 'kind', 'sort_order', 'is_archived'],
    'transactions': [
      'id',
      'type',
      'amount_minor',
      'account_id',
      'to_account_id',
      'category_id',
      'occurred_on',
      'note',
      'created_at',
      'updated_at',
    ],
    'budgets': [
      'id',
      'category_id',
      'month',
      'amount_minor',
      'created_at',
      'updated_at',
    ],
    'savings_goals': [
      'id',
      'name',
      'target_minor',
      'target_date',
      'note',
      'is_archived',
      'created_at',
      'updated_at',
    ],
    'savings_allocations': [
      'id',
      'goal_id',
      'account_id',
      'amount_minor',
      'occurred_on',
      'note',
      'created_at',
    ],
    'remittances': [
      'id',
      'receiver_name',
      'amount_sent_minor',
      'fee_minor',
      'exchange_rate_micro',
      'amount_received_minor',
      'method',
      'status',
      'sent_on',
      'received_on',
      'reference',
      'note',
      'account_id',
      'transaction_id',
      'created_at',
      'updated_at',
    ],
    'tasks': [
      'id',
      'title',
      'note',
      'due_date',
      'due_time',
      'priority',
      'is_done',
      'completed_at',
      'reminder_minutes_before',
      // Schema v10 repeat columns. A backup made before v10 simply
      // has none of these; restore fills the defaults.
      'reminder_daily',
      'repeat_kind',
      'repeat_interval',
      'repeat_until_date',
      'repeat_max_count',
      'repeat_anchor_day',
      'series_id',
      'occurrence_number',
      'created_at',
      'updated_at',
    ],
    'work_jobs': [
      'id',
      'company',
      'site',
      'contact_name',
      'contact_phone',
      'pay_type',
      'rate_minor',
      'overtime_rate_minor',
      'pay_schedule',
      'pay_day',
      'start_date',
      'end_date',
      'is_active',
      'note',
      'created_at',
      'updated_at',
    ],
    'work_entries': [
      'id',
      'kind',
      'work_date',
      'basic_minutes',
      'overtime_minutes',
      'title',
      'person_name',
      'promised_minor',
      'received_minor',
      'job_id',
      'currency_code',
      'note',
      'created_at',
      'updated_at',
    ],
    'work_receipts': [
      'id',
      'work_entry_id',
      'amount_minor',
      'received_on',
      'account_id',
      'transaction_id',
      'note',
      'created_at',
      'updated_at',
    ],
    'recurring_rules': [
      'id',
      'kind',
      'title',
      'amount_minor',
      'account_id',
      'category_id',
      'day_of_month',
      'remind_days_before',
      'is_active',
      'note',
      'created_at',
      'updated_at',
    ],
    'recurring_occurrences': [
      'id',
      'rule_id',
      'period',
      'status',
      'transaction_id',
      'snoozed_until',
      'created_at',
      'updated_at',
    ],
    'loans': [
      'id',
      'kind',
      'person_name',
      'amount_minor',
      'currency_code',
      'account_id',
      'transaction_id',
      'occurred_on',
      'due_on',
      'note',
      'created_at',
      'updated_at',
    ],
    'loan_payments': [
      'id',
      'loan_id',
      'amount_minor',
      'account_id',
      'transaction_id',
      'paid_on',
      'note',
      'created_at',
      'updated_at',
    ],
    'cash_reconciliations': [
      'id',
      'account_id',
      'counted_minor',
      'app_balance_minor',
      'difference_minor',
      'adjusted',
      'transaction_id',
      'reason',
      'reconciled_on',
      'created_at',
      'updated_at',
    ],
    'documents': [
      'id',
      'title',
      'type_code',
      'type_label',
      'holder_name',
      'document_number',
      'issued_on',
      'expiry_on',
      'remind_days_before',
      'note',
      'created_at',
      'updated_at',
    ],
    'document_renewals': [
      'id',
      'document_id',
      'previous_expiry_on',
      'new_expiry_on',
      'renewed_on',
      'note',
      'created_at',
    ],
    'bills': [
      'id',
      'name',
      'amount_minor',
      'is_variable',
      'account_id',
      'category_id',
      'frequency',
      'anchor_date',
      'remind_days_before',
      'is_active',
      'note',
      'created_at',
      'updated_at',
    ],
    'bill_payments': [
      'id',
      'bill_id',
      'period_key',
      'due_on',
      'amount_minor',
      'account_id',
      'transaction_id',
      'paid_on',
      'note',
      'created_at',
      'updated_at',
    ],
    'salary_slips': [
      'id',
      'period',
      'job_id',
      'employer_name',
      'expected_minor',
      'actual_received_minor',
      'received_on',
      'account_id',
      'transaction_id',
      'status',
      'note',
      'created_at',
      'updated_at',
    ],
    'salary_deductions': [
      'id',
      'slip_id',
      'name',
      'amount_minor',
      'sort_order',
      'created_at',
      'updated_at',
    ],
    'home_entries': [
      'id',
      'kind',
      'category_code',
      'member_name',
      'amount_minor',
      'occurred_on',
      'note',
      'remittance_id',
      'created_at',
      'updated_at',
    ],
    'home_budgets': [
      'id',
      'category_code',
      'month',
      'amount_minor',
      'created_at',
      'updated_at',
    ],
  };

  /// `my_life_os_backup_20261220_063015.json` for the given moment
  /// (local time, so the name matches the clock on the phone).
  static String fileNameFor(DateTime moment) {
    String two(int value) => value.toString().padLeft(2, '0');
    final date = '${moment.year}${two(moment.month)}${two(moment.day)}';
    final time =
        '${two(moment.hour)}${two(moment.minute)}${two(moment.second)}';
    return 'my_life_os_backup_${date}_$time.json';
  }

  static bool isBackupFileName(String name) =>
      name.startsWith('my_life_os_backup_') && name.endsWith('.json');

  /// Record count for showing in the backup list, or null when the
  /// text cannot be read as a backup. This is display only: it does
  /// NOT validate the contents (that is [decode], run before any
  /// restore), so a damaged file simply shows no count.
  static int? tryRecordCount(String text) {
    if (text.length > maxBackupTextLength) return null;
    try {
      final root = jsonDecode(text);
      if (root is! Map || root['app'] != appName) return null;
      final tables = root['tables'];
      if (tables is! Map) return null;
      var total = 0;
      for (final rows in tables.values) {
        if (rows is! List) return null;
        total += rows.length;
      }
      return total;
    } on FormatException {
      return null;
    }
  }

  /// Turns the current data into the backup JSON text.
  static String encode({
    required DateTime exportedAt,
    required int databaseSchemaVersion,
    required Map<String, List<Map<String, Object?>>> tables,
  }) {
    final orderedTables = <String, Object?>{
      for (final table in tablesInRestoreOrder)
        if (tables.containsKey(table)) table: tables[table],
    };
    return const JsonEncoder.withIndent('  ').convert({
      'app': appName,
      'backup_format_version': formatVersion,
      'exported_at': exportedAt.toUtc().toIso8601String(),
      'database_schema_version': databaseSchemaVersion,
      'tables': orderedTables,
    });
  }

  /// Parses and checks backup JSON text.
  ///
  /// [appSchemaVersion] is the newest database structure this build of the
  /// app understands. A backup from a newer structure is refused, because
  /// this build would not know what its extra data means.
  ///
  /// Throws [BackupException] with a plain-words message on any problem.
  /// A real backup of years of personal data is still only a few MB.
  /// Anything far bigger is damaged or hostile; refuse before parsing.
  static const int maxBackupTextLength = 50 * 1024 * 1024;
  static const int maxTotalRows = 200000;
  static const int maxTextLength = 10000;

  static BackupData decode(String text, {required int appSchemaVersion}) {
    if (text.length > maxBackupTextLength) {
      throw const BackupException(
        'This backup file is too large to be a My Life OS backup. '
        'Nothing was restored.',
      );
    }
    final Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const BackupException(
        'This file is not a My Life OS backup (it is not valid JSON).',
      );
    }

    if (root is! Map) {
      throw const BackupException('This file is not a My Life OS backup.');
    }

    if (root['app'] != appName) {
      throw const BackupException('This file is not a My Life OS backup.');
    }

    final fileFormatVersion = root['backup_format_version'];
    if (fileFormatVersion is! int || fileFormatVersion < 1) {
      throw const BackupException(
        'This backup file is damaged (missing format version).',
      );
    }
    if (fileFormatVersion > formatVersion) {
      throw const BackupException(
        'This backup was made by a newer version of the app. '
        'Update the app first, then restore.',
      );
    }

    final schemaVersion = root['database_schema_version'];
    if (schemaVersion is! int || schemaVersion < 1) {
      throw const BackupException(
        'This backup file is damaged (missing database version).',
      );
    }
    if (schemaVersion > appSchemaVersion) {
      throw BackupException(
        'This backup uses database version $schemaVersion, but this '
        'build of the app only understands version $appSchemaVersion. '
        'Update the app first, then restore.',
      );
    }

    final exportedAtText = root['exported_at'];
    final exportedAt = exportedAtText is String
        ? DateTime.tryParse(exportedAtText)
        : null;
    if (exportedAt == null) {
      throw const BackupException(
        'This backup file is damaged (missing export date).',
      );
    }

    final rawTables = root['tables'];
    if (rawTables is! Map) {
      throw const BackupException(
        'This backup file is damaged (no data tables).',
      );
    }

    for (final required in requiredTables) {
      if (!rawTables.containsKey(required)) {
        throw BackupException(
          'This backup file is damaged (the "$required" data is missing).',
        );
      }
    }

    // A backup claiming a newer database version must actually contain
    // the tables that version added. Otherwise restoring it would
    // silently wipe those tables (missing table = emptied on restore).
    const tablesBySchemaVersion = <int, List<String>>{
      3: ['budgets'],
      4: ['savings_goals', 'savings_allocations'],
      5: ['remittances'],
      6: ['tasks'],
      7: ['work_entries', 'work_receipts'],
      8: ['recurring_rules', 'recurring_occurrences'],
      9: ['work_jobs'],
      11: ['loans', 'loan_payments'],
      12: [
        'cash_reconciliations',
        'documents',
        'document_renewals',
        'bills',
        'bill_payments',
        'salary_slips',
        'salary_deductions',
        'home_entries',
        'home_budgets',
      ],
    };
    for (final entry in tablesBySchemaVersion.entries) {
      if (schemaVersion < entry.key) continue;
      for (final table in entry.value) {
        if (!rawTables.containsKey(table)) {
          throw BackupException(
            'This backup file is damaged (it says database version '
            '$schemaVersion but the "$table" data is missing). '
            'Nothing was restored.',
          );
        }
      }
    }

    final tables = <String, List<Map<String, Object?>>>{};
    for (final entry in rawTables.entries) {
      final table = entry.key;
      if (table is! String || !allowedColumns.containsKey(table)) {
        throw BackupException(
          'This backup contains data this app does not know ("$table"). '
          'Nothing was restored.',
        );
      }
      tables[table] = _decodeRows(table, entry.value);
    }
    final totalRows = tables.values.fold(0, (sum, rows) => sum + rows.length);
    if (totalRows > maxTotalRows) {
      throw const BackupException(
        'This backup file has too many records to be a My Life OS '
        'backup. Nothing was restored.',
      );
    }

    return BackupData(
      exportedAt: exportedAt,
      databaseSchemaVersion: schemaVersion,
      tables: tables,
    );
  }

  static List<Map<String, Object?>> _decodeRows(String table, Object? raw) {
    if (raw is! List) {
      throw BackupException(
        'This backup file is damaged ("$table" is not a list).',
      );
    }
    final allowed = allowedColumns[table]!.toSet();
    final rows = <Map<String, Object?>>[];
    for (final rawRow in raw) {
      if (rawRow is! Map || rawRow.isEmpty) {
        throw BackupException(
          'This backup file is damaged (a "$table" row is not readable).',
        );
      }
      final row = <String, Object?>{};
      for (final cell in rawRow.entries) {
        final column = cell.key;
        if (column is! String || !allowed.contains(column)) {
          throw BackupException(
            'This backup contains a column this app does not know '
            '("$table.$column"). Nothing was restored.',
          );
        }
        final value = cell.value;
        // No column in this app stores decimals, booleans, lists or
        // objects: money is whole minor units, flags are 0/1. Anything
        // else means the file was not written by this app, and letting
        // it into SQLite could crash every screen that reads it back.
        if (value != null && value is! int && value is! String) {
          throw BackupException(
            'This backup file is damaged (a "$table.$column" value is '
            'not readable). Nothing was restored.',
          );
        }
        if (value is String && value.length > maxTextLength) {
          throw BackupException(
            'This backup file is damaged (a "$table.$column" value is '
            'too long). Nothing was restored.',
          );
        }
        row[column] = value;
      }
      _validateRow(table, row);
      rows.add(row);
    }
    return rows;
  }

  // -------------------------------------------------------------------
  // Per-column type and range checks.
  //
  // The table/column allowlist alone is not enough: SQLite would happily
  // store text in a money column, and the app would then crash reading
  // it back. Every value is checked here, before anything is restored,
  // so a damaged or hand-edited file can never poison the database.
  // -------------------------------------------------------------------

  static Never _damaged(String table, String column) {
    throw BackupException(
      'This backup file is damaged (a "$table.$column" value is not '
      'valid). Nothing was restored.',
    );
  }

  static void _validateRow(String table, Map<String, Object?> row) {
    // Identity: every table except app_settings is keyed by a positive
    // whole-number id, and links between rows depend on it.
    if (table == 'app_settings') {
      // Exactly the keys the app writes (SettingKeys.all). An unknown
      // key means the file was not written by this app.
      final key = row['key'];
      if (key is! String || !SettingKeys.all.contains(key)) {
        _damaged(table, 'key');
      }
      final value = row['value'];
      if (value is! String) _damaged(table, 'value');
      // Each known key has one shape; anything else is poisoned.
      final validValue = switch (key) {
        SettingKeys.currency => RegExp(r'^[A-Za-z]{3}$').hasMatch(value),
        SettingKeys.savingsRemindersEnabled => value == '0' || value == '1',
        SettingKeys.savingsReminderTime => RegExp(
          r'^([01]\d|2[0-3]):[0-5]\d$',
        ).hasMatch(value),
        // A person's name as typed (may be empty = use the default).
        SettingKeys.dutySlipEmployeeName => value.length <= 200,
        SettingKeys.appTheme => const {
          'green',
          'blue',
          'gold',
          'dark',
        }.contains(value),
        SettingKeys.appLanguage => value == 'en' || value == 'bn',
        _ => false,
      };
      if (!validValue) _damaged(table, 'value');
      _optionalTimestamp(table, row, 'updated_at');
      return;
    }
    final id = row['id'];
    if (id is! int || id <= 0) _damaged(table, 'id');

    switch (table) {
      case 'accounts':
        _text(table, row, 'name', nonEmpty: true);
        _text(table, row, 'type', nonEmpty: true);
        final currency = _text(table, row, 'currency_code');
        if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(currency)) {
          _damaged(table, 'currency_code');
        }
        _int(table, row, 'opening_balance_minor');
        _flag(table, row, 'is_archived');
        _timestamps(table, row);
      case 'categories':
        _text(table, row, 'name', nonEmpty: true);
        _oneOf(table, row, 'kind', const {'income', 'expense'});
        _int(table, row, 'sort_order');
        _flag(table, row, 'is_archived');
      case 'transactions':
        final type = _oneOf(table, row, 'type', const {
          'income',
          'expense',
          'transfer',
          'loan_out',
          'loan_in',
          'adjustment_in',
          'adjustment_out',
        });
        _int(table, row, 'amount_minor', min: 1);
        _int(table, row, 'account_id', min: 1);
        _optionalInt(table, row, 'to_account_id', min: 1);
        _optionalInt(table, row, 'category_id', min: 1);
        // Same shape rule as the database CHECK, checked early so the
        // message is plain words instead of a raw database error.
        if (type == 'transfer') {
          if (row['to_account_id'] == null ||
              row['to_account_id'] == row['account_id'] ||
              row['category_id'] != null) {
            _damaged(table, 'type');
          }
        } else if (type == 'loan_out' ||
            type == 'loan_in' ||
            type == 'adjustment_in' ||
            type == 'adjustment_out') {
          // Dena-Paona and Cash milano movements have no category
          // and no destination.
          if (row['to_account_id'] != null || row['category_id'] != null) {
            _damaged(table, 'type');
          }
        } else if (row['to_account_id'] != null || row['category_id'] == null) {
          _damaged(table, 'type');
        }
        _date(table, row, 'occurred_on');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'budgets':
        _int(table, row, 'category_id', min: 1);
        final month = _text(table, row, 'month');
        if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) {
          _damaged(table, 'month');
        }
        _int(table, row, 'amount_minor', min: 1);
        _timestamps(table, row);
      case 'savings_goals':
        _text(table, row, 'name', nonEmpty: true);
        _int(table, row, 'target_minor', min: 1);
        _optionalDate(table, row, 'target_date');
        _optionalText(table, row, 'note');
        _flag(table, row, 'is_archived');
        _timestamps(table, row);
      case 'savings_allocations':
        _int(table, row, 'goal_id', min: 1);
        _int(table, row, 'account_id', min: 1);
        final amount = _int(table, row, 'amount_minor');
        if (amount == 0) _damaged(table, 'amount_minor');
        _date(table, row, 'occurred_on');
        _optionalText(table, row, 'note');
        _optionalTimestamp(table, row, 'created_at');
      case 'remittances':
        _text(table, row, 'receiver_name', nonEmpty: true);
        _int(table, row, 'amount_sent_minor', min: 1);
        _int(table, row, 'fee_minor', min: 0);
        _int(table, row, 'exchange_rate_micro', min: 1);
        _int(table, row, 'amount_received_minor', min: 0);
        _oneOf(table, row, 'method', const {
          'bank',
          'mobile_banking',
          'exchange_house',
          'cash',
          'other',
        });
        final status = _oneOf(table, row, 'status', const {'sent', 'received'});
        _date(table, row, 'sent_on');
        _optionalDate(table, row, 'received_on');
        if (status == 'received' && row['received_on'] == null) {
          _damaged(table, 'received_on');
        }
        _optionalText(table, row, 'reference');
        _optionalText(table, row, 'note');
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'transaction_id', min: 1);
        _timestamps(table, row);
      case 'tasks':
        _text(table, row, 'title', nonEmpty: true);
        _optionalText(table, row, 'note');
        _optionalDate(table, row, 'due_date');
        final dueTime = row['due_time'];
        if (dueTime != null &&
            (dueTime is! String ||
                !RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(dueTime))) {
          _damaged(table, 'due_time');
        }
        _oneOf(table, row, 'priority', const {'low', 'normal', 'high'});
        _flag(table, row, 'is_done');
        _optionalTimestamp(table, row, 'completed_at');
        if ((row['is_done'] == 1) != (row['completed_at'] != null)) {
          _damaged(table, 'completed_at');
        }
        final reminder = row['reminder_minutes_before'];
        if (reminder != null &&
            (reminder is! int ||
                !const {0, 15, 60, 1440}.contains(reminder) ||
                row['due_date'] == null ||
                row['due_time'] == null)) {
          _damaged(table, 'reminder_minutes_before');
        }
        // Repeat fields (v10): absent in older backups = no repeat.
        final repeatKind = row['repeat_kind'];
        if (repeatKind != null &&
            (repeatKind is! String ||
                !const {
                  'none',
                  'daily',
                  'weekly',
                  'monthly',
                  'yearly',
                }.contains(repeatKind))) {
          _damaged(table, 'repeat_kind');
        }
        final repeats = repeatKind != null && repeatKind != 'none';
        if (repeats && row['due_date'] == null) {
          _damaged(table, 'repeat_kind');
        }
        _optionalInt(table, row, 'repeat_interval', min: 1);
        final interval = row['repeat_interval'];
        if (interval is int && interval > 365) {
          _damaged(table, 'repeat_interval');
        }
        _optionalDate(table, row, 'repeat_until_date');
        _optionalInt(table, row, 'repeat_max_count', min: 1);
        if (row['repeat_until_date'] != null &&
            row['repeat_max_count'] != null) {
          _damaged(table, 'repeat_max_count');
        }
        _optionalInt(table, row, 'repeat_anchor_day', min: 1);
        final anchor = row['repeat_anchor_day'];
        if (anchor is int && anchor > 31) {
          _damaged(table, 'repeat_anchor_day');
        }
        _optionalInt(table, row, 'series_id', min: 1);
        _optionalInt(table, row, 'occurrence_number', min: 1);
        final daily = row['reminder_daily'];
        if (daily != null && daily != 0 && daily != 1) {
          _damaged(table, 'reminder_daily');
        }
        if (daily == 1 &&
            (row['due_date'] == null || row['due_time'] == null)) {
          _damaged(table, 'reminder_daily');
        }
        _timestamps(table, row);
      case 'work_jobs':
        _text(table, row, 'company', nonEmpty: true);
        _optionalText(table, row, 'site');
        _optionalText(table, row, 'contact_name');
        _optionalText(table, row, 'contact_phone');
        final phone = row['contact_phone'];
        if (phone is String &&
            phone.trim().isNotEmpty &&
            !RegExp(r'^\+?[0-9][0-9 ()-]{4,18}[0-9]$').hasMatch(phone.trim())) {
          _damaged(table, 'contact_phone');
        }
        _oneOf(table, row, 'pay_type', const {'hourly', 'daily', 'monthly'});
        _optionalInt(table, row, 'rate_minor', min: 1);
        _optionalInt(table, row, 'overtime_rate_minor', min: 1);
        final schedule = _oneOf(table, row, 'pay_schedule', const {
          'daily',
          'weekly',
          'every_15_days',
          'monthly_date',
        });
        final payDay = row['pay_day'];
        if (payDay != null) {
          final valid = switch (schedule) {
            'weekly' => payDay is int && payDay >= 1 && payDay <= 7,
            'monthly_date' => payDay is int && payDay >= 1 && payDay <= 31,
            _ => false,
          };
          if (!valid) _damaged(table, 'pay_day');
        }
        _date(table, row, 'start_date');
        _optionalDate(table, row, 'end_date');
        final endDate = row['end_date'];
        if (endDate is String &&
            endDate.compareTo(row['start_date'] as String) < 0) {
          _damaged(table, 'end_date');
        }
        _flag(table, row, 'is_active');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'work_entries':
        final kind = _oneOf(table, row, 'kind', const {'duty', 'extra'});
        _date(table, row, 'work_date');
        _int(table, row, 'basic_minutes', min: 0);
        _int(table, row, 'overtime_minutes', min: 0);
        if ((row['basic_minutes'] as int) > 1440) {
          _damaged(table, 'basic_minutes');
        }
        if ((row['overtime_minutes'] as int) > 1440) {
          _damaged(table, 'overtime_minutes');
        }
        _optionalText(table, row, 'title');
        _optionalText(table, row, 'person_name');
        if (kind == 'extra' &&
            ((row['title'] as String?)?.trim().isEmpty ?? true)) {
          _damaged(table, 'title');
        }
        if (kind == 'extra' &&
            ((row['person_name'] as String?)?.trim().isEmpty ?? true)) {
          _damaged(table, 'person_name');
        }
        _optionalInt(table, row, 'promised_minor', min: 0);
        final received = _int(table, row, 'received_minor', min: 0);
        final promised = row['promised_minor'];
        if (promised is int && received > promised) {
          _damaged(table, 'received_minor');
        }
        // Job link (schema v9). Older backups have no job_id column
        // at all; the foreign-key check on restore proves the job
        // exists when one is named.
        _optionalInt(table, row, 'job_id', min: 1);
        if (row['currency_code'] != 'QAR') _damaged(table, 'currency_code');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'work_receipts':
        _int(table, row, 'work_entry_id', min: 1);
        _int(table, row, 'amount_minor', min: 1);
        _date(table, row, 'received_on');
        _optionalInt(table, row, 'account_id', min: 1);
        _optionalInt(table, row, 'transaction_id', min: 1);
        if ((row['account_id'] == null) != (row['transaction_id'] == null)) {
          _damaged(table, 'account_id');
        }
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'recurring_rules':
        _oneOf(table, row, 'kind', const {'income', 'expense'});
        _text(table, row, 'title', nonEmpty: true);
        // Null amount = varies (salary); null day = any day this month.
        _optionalInt(table, row, 'amount_minor', min: 1);
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'category_id', min: 1);
        final day = row['day_of_month'];
        if (day != null && (day is! int || day < 1 || day > 31)) {
          _damaged(table, 'day_of_month');
        }
        final remind = _int(table, row, 'remind_days_before', min: 0);
        if (remind > 30) _damaged(table, 'remind_days_before');
        _flag(table, row, 'is_active');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'recurring_occurrences':
        _int(table, row, 'rule_id', min: 1);
        final period = _text(table, row, 'period');
        if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period)) {
          _damaged(table, 'period');
        }
        final status = _oneOf(table, row, 'status', const {
          'pending',
          'confirmed',
          'skipped',
        });
        _optionalInt(table, row, 'transaction_id', min: 1);
        // Confirmed always links its one transaction; pending/skipped
        // never do, or a month could post twice after a restore.
        if ((status == 'confirmed') != (row['transaction_id'] != null)) {
          _damaged(table, 'transaction_id');
        }
        _optionalDate(table, row, 'snoozed_until');
        if (status != 'pending' && row['snoozed_until'] != null) {
          _damaged(table, 'snoozed_until');
        }
        _timestamps(table, row);
      case 'loans':
        _oneOf(table, row, 'kind', const {'gave', 'took'});
        _text(table, row, 'person_name', nonEmpty: true);
        _int(table, row, 'amount_minor', min: 1);
        final currency = _text(table, row, 'currency_code');
        if (!RegExp(r'^[A-Za-z]{3}$').hasMatch(currency)) {
          _damaged(table, 'currency_code');
        }
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'transaction_id', min: 1);
        _date(table, row, 'occurred_on');
        _optionalDate(table, row, 'due_on');
        final dueOn = row['due_on'];
        if (dueOn is String &&
            dueOn.compareTo(row['occurred_on'] as String) < 0) {
          _damaged(table, 'due_on');
        }
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'loan_payments':
        _int(table, row, 'loan_id', min: 1);
        _int(table, row, 'amount_minor', min: 1);
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'transaction_id', min: 1);
        _date(table, row, 'paid_on');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'cash_reconciliations':
        _int(table, row, 'account_id', min: 1);
        final counted = _int(table, row, 'counted_minor', min: 0);
        final appBalance = _int(table, row, 'app_balance_minor');
        final difference = _int(table, row, 'difference_minor');
        // The three snapshot numbers must agree, or the record of
        // what was counted (and adjusted) cannot be trusted.
        if (difference != counted - appBalance) {
          _damaged(table, 'difference_minor');
        }
        _flag(table, row, 'adjusted');
        _optionalInt(table, row, 'transaction_id', min: 1);
        _optionalText(table, row, 'reason');
        if (row['adjusted'] == 1) {
          // An adjustment always links its one transaction, the
          // difference is never zero, and a reason is required.
          final reason = row['reason'];
          if (row['transaction_id'] == null ||
              difference == 0 ||
              reason is! String ||
              reason.trim().isEmpty) {
            _damaged(table, 'adjusted');
          }
        } else if (row['transaction_id'] != null) {
          _damaged(table, 'transaction_id');
        }
        _date(table, row, 'reconciled_on');
        _timestamps(table, row);
      case 'documents':
        _text(table, row, 'title', nonEmpty: true);
        _text(table, row, 'type_code', nonEmpty: true);
        _optionalText(table, row, 'type_label');
        _text(table, row, 'holder_name');
        _optionalText(table, row, 'document_number');
        _optionalDate(table, row, 'issued_on');
        _optionalDate(table, row, 'expiry_on');
        final issuedOn = row['issued_on'];
        final expiryOn = row['expiry_on'];
        if (issuedOn is String &&
            expiryOn is String &&
            expiryOn.compareTo(issuedOn) < 0) {
          _damaged(table, 'expiry_on');
        }
        final remind = _int(table, row, 'remind_days_before', min: 0);
        if (remind > 365) _damaged(table, 'remind_days_before');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'document_renewals':
        _int(table, row, 'document_id', min: 1);
        _optionalDate(table, row, 'previous_expiry_on');
        _date(table, row, 'new_expiry_on');
        _date(table, row, 'renewed_on');
        _optionalText(table, row, 'note');
        _optionalTimestamp(table, row, 'created_at', required: true);
      case 'bills':
        _text(table, row, 'name', nonEmpty: true);
        _optionalInt(table, row, 'amount_minor', min: 1);
        _flag(table, row, 'is_variable');
        // A fixed bill must name its amount; only a variable bill
        // may leave it unknown.
        if (row['is_variable'] == 0 && row['amount_minor'] == null) {
          _damaged(table, 'amount_minor');
        }
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'category_id', min: 1);
        _oneOf(table, row, 'frequency', const {'monthly', 'weekly', 'yearly'});
        _date(table, row, 'anchor_date');
        final remind = _int(table, row, 'remind_days_before', min: 0);
        if (remind > 30) _damaged(table, 'remind_days_before');
        _flag(table, row, 'is_active');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'bill_payments':
        _int(table, row, 'bill_id', min: 1);
        final periodKey = _text(table, row, 'period_key', nonEmpty: true);
        // Monthly 'YYYY-MM', yearly 'YYYY', weekly the due date.
        // Which one fits is cross-checked against the bill on
        // restore; here the shape itself must be one of the three.
        final periodOk =
            RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(periodKey) ||
            RegExp(r'^\d{4}$').hasMatch(periodKey) ||
            _isRealDate(periodKey);
        if (!periodOk) _damaged(table, 'period_key');
        _date(table, row, 'due_on');
        _int(table, row, 'amount_minor', min: 1);
        _int(table, row, 'account_id', min: 1);
        _int(table, row, 'transaction_id', min: 1);
        _date(table, row, 'paid_on');
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'salary_slips':
        final period = _text(table, row, 'period');
        if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period)) {
          _damaged(table, 'period');
        }
        _optionalInt(table, row, 'job_id', min: 1);
        _text(table, row, 'employer_name', nonEmpty: true);
        _int(table, row, 'expected_minor', min: 0);
        _optionalInt(table, row, 'actual_received_minor', min: 0);
        _optionalDate(table, row, 'received_on');
        _optionalInt(table, row, 'account_id', min: 1);
        _optionalInt(table, row, 'transaction_id', min: 1);
        final status = _oneOf(table, row, 'status', const {
          'expected',
          'received',
        });
        // Expected and received must be honest: received names the
        // actual amount and date; expected has neither, and no
        // income transaction. A linked income needs its account.
        if (status == 'received') {
          if (row['actual_received_minor'] == null ||
              row['received_on'] == null) {
            _damaged(table, 'status');
          }
        } else if (row['actual_received_minor'] != null ||
            row['received_on'] != null ||
            row['transaction_id'] != null) {
          _damaged(table, 'status');
        }
        if (row['transaction_id'] != null && row['account_id'] == null) {
          _damaged(table, 'account_id');
        }
        _optionalText(table, row, 'note');
        _timestamps(table, row);
      case 'salary_deductions':
        _int(table, row, 'slip_id', min: 1);
        _text(table, row, 'name', nonEmpty: true);
        _int(table, row, 'amount_minor', min: 1);
        _int(table, row, 'sort_order');
        _timestamps(table, row);
      case 'home_entries':
        final kind = _oneOf(table, row, 'kind', const {
          'income',
          'expense',
          'opening',
        });
        _text(table, row, 'category_code', nonEmpty: true);
        _text(table, row, 'member_name');
        _int(table, row, 'amount_minor', min: 1);
        _date(table, row, 'occurred_on');
        _optionalText(table, row, 'note');
        _optionalInt(table, row, 'remittance_id', min: 1);
        if (row['remittance_id'] != null && kind != 'income') {
          _damaged(table, 'remittance_id');
        }
        _timestamps(table, row);
      case 'home_budgets':
        _text(table, row, 'category_code', nonEmpty: true);
        final month = _text(table, row, 'month');
        if (!RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(month)) {
          _damaged(table, 'month');
        }
        _int(table, row, 'amount_minor', min: 1);
        _timestamps(table, row);
    }
  }

  /// Money and ids stay far below 64-bit overflow even after summing
  /// every row in the file.
  static const int _maxIntMagnitude = 9000000000000000;

  static int _int(
    String table,
    Map<String, Object?> row,
    String column, {
    int? min,
  }) {
    final value = row[column];
    if (value is! int ||
        value.abs() > _maxIntMagnitude ||
        (min != null && value < min)) {
      _damaged(table, column);
    }
    return value;
  }

  static void _optionalInt(
    String table,
    Map<String, Object?> row,
    String column, {
    int? min,
  }) {
    if (row[column] == null) return;
    _int(table, row, column, min: min);
  }

  static void _flag(String table, Map<String, Object?> row, String column) {
    final value = row[column];
    if (value is! int || (value != 0 && value != 1)) {
      _damaged(table, column);
    }
  }

  static String _text(
    String table,
    Map<String, Object?> row,
    String column, {
    bool nonEmpty = false,
  }) {
    final value = row[column];
    if (value is! String || (nonEmpty && value.trim().isEmpty)) {
      _damaged(table, column);
    }
    return value;
  }

  static void _optionalText(
    String table,
    Map<String, Object?> row,
    String column,
  ) {
    final value = row[column];
    if (value != null && value is! String) _damaged(table, column);
  }

  static String _oneOf(
    String table,
    Map<String, Object?> row,
    String column,
    Set<String> allowed,
  ) {
    final value = _text(table, row, column);
    if (!allowed.contains(value)) _damaged(table, column);
    return value;
  }

  static bool _isRealDate(String value) {
    final match = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$').firstMatch(value);
    if (match == null) return false;
    final year = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final day = int.parse(match.group(3)!);
    final date = DateTime.utc(year, month, day);
    return date.year == year && date.month == month && date.day == day;
  }

  static void _date(String table, Map<String, Object?> row, String column) {
    final value = row[column];
    if (value is! String || !_isRealDate(value)) _damaged(table, column);
  }

  static void _optionalDate(
    String table,
    Map<String, Object?> row,
    String column,
  ) {
    if (row[column] == null) return;
    _date(table, row, column);
  }

  static void _timestamps(String table, Map<String, Object?> row) {
    _optionalTimestamp(table, row, 'created_at', required: true);
    _optionalTimestamp(table, row, 'updated_at', required: true);
  }

  static void _optionalTimestamp(
    String table,
    Map<String, Object?> row,
    String column, {
    bool required = false,
  }) {
    final value = row[column];
    if (value == null) {
      if (required) _damaged(table, column);
      return;
    }
    if (value is! String || DateTime.tryParse(value) == null) {
      _damaged(table, column);
    }
  }
}
