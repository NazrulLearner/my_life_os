import 'dart:convert';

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
///   "database_schema_version": 6,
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
  static BackupData decode(String text, {required int appSchemaVersion}) {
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
        // SQLite values are only ever whole numbers, decimals, text, or
        // null. Anything else (true/false, a list, a nested object) means
        // the file was not written by this app.
        if (value != null &&
            value is! int &&
            value is! String &&
            !(value is double && value.isFinite)) {
          throw BackupException(
            'This backup file is damaged (a "$table.$column" value is '
            'not readable).',
          );
        }
        row[column] = value;
      }
      rows.add(row);
    }
    return rows;
  }
}
