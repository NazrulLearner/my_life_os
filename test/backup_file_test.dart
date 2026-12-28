import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';
import 'package:my_life_os/features/settings/domain/savings_reminder_settings.dart';

Map<String, List<Map<String, Object?>>> sampleTables() => {
  'app_settings': [
    {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-20'},
  ],
  'accounts': [
    {
      'id': 1,
      'name': 'Cash',
      'type': 'cash',
      'currency_code': 'QAR',
      'opening_balance_minor': 5000,
      'is_archived': 0,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'categories': [
    {
      'id': 1,
      'name': 'Salary',
      'kind': 'income',
      'sort_order': 1,
      'is_archived': 0,
    },
  ],
  'transactions': [
    {
      'id': 1,
      'type': 'income',
      'amount_minor': 10000,
      'account_id': 1,
      'to_account_id': null,
      'category_id': 1,
      'occurred_on': '2026-12-20',
      'note': null,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'budgets': [],
  'savings_goals': [],
  'savings_allocations': [],
  'remittances': [],
  'tasks': [
    {
      'id': 1,
      'title': 'Duty at 5 AM',
      'note': null,
      'due_date': '2026-12-21',
      'due_time': '05:00',
      'priority': 'high',
      'is_done': 0,
      'completed_at': null,
      'reminder_minutes_before': 60,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'work_jobs': [],
  'work_entries': [
    {
      'id': 1,
      'kind': 'extra',
      'work_date': '2026-12-19',
      'basic_minutes': 420,
      'overtime_minutes': 0,
      'title': 'Plumbing',
      'person_name': 'Contractor',
      'promised_minor': 77000,
      'received_minor': 60000,
      'currency_code': 'QAR',
      'note': null,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'work_receipts': [
    {
      'id': 1,
      'work_entry_id': 1,
      'amount_minor': 60000,
      'received_on': '2026-12-20',
      'account_id': null,
      'transaction_id': null,
      'note': null,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  // Salary: amount and day vary (both null), December still pending.
  'recurring_rules': [
    {
      'id': 1,
      'kind': 'income',
      'title': 'Salary',
      'amount_minor': null,
      'account_id': 1,
      'category_id': 1,
      'day_of_month': null,
      'remind_days_before': 3,
      'is_active': 1,
      'note': null,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'recurring_occurrences': [
    {
      'id': 1,
      'rule_id': 1,
      'period': '2026-12',
      'status': 'pending',
      'transaction_id': null,
      'snoozed_until': null,
      'created_at': '2026-12-20',
      'updated_at': '2026-12-20',
    },
  ],
  'loans': [],
  'loan_payments': [],
  'cash_reconciliations': [],
  'documents': [],
  'document_renewals': [],
  'bills': [],
  'bill_payments': [],
  'salary_slips': [],
  'salary_deductions': [],
  'home_entries': [],
  'home_budgets': [],
};

String sampleBackup({
  int formatVersion = BackupFile.formatVersion,
  int schemaVersion = 4,
  Map<String, Object?>? tables,
}) {
  return jsonEncode({
    'app': 'My Life OS',
    'backup_format_version': formatVersion,
    'exported_at': '2026-12-20T03:30:00.000Z',
    'database_schema_version': schemaVersion,
    'tables': tables ?? sampleTables(),
  });
}

void main() {
  group('BackupFile.encode / decode', () {
    test('round-trips all tables and metadata', () {
      final text = BackupFile.encode(
        exportedAt: DateTime.utc(2026, 12, 20, 3, 30),
        databaseSchemaVersion: 9,
        tables: sampleTables(),
      );
      final backup = BackupFile.decode(text, appSchemaVersion: 9);

      expect(backup.databaseSchemaVersion, 9);
      expect(backup.exportedAt, DateTime.utc(2026, 12, 20, 3, 30));
      expect(backup.tables.keys, containsAll(BackupFile.tablesInRestoreOrder));
      expect(backup.tables['accounts']!.single['name'], 'Cash');
      expect(backup.tables['transactions']!.single['to_account_id'], isNull);
      expect(backup.tables['tasks']!.single['title'], 'Duty at 5 AM');
      expect(backup.tables['recurring_rules']!.single['amount_minor'], isNull);
      expect(
        backup.tables['recurring_occurrences']!.single['status'],
        'pending',
      );
      expect(backup.totalRows, 9);
    });

    test('accepts a backup from an older database version', () {
      final tables = sampleTables()
        ..remove('budgets')
        ..remove('savings_goals')
        ..remove('savings_allocations')
        ..remove('remittances')
        ..remove('tasks')
        ..remove('work_entries')
        ..remove('work_receipts')
        ..remove('recurring_rules')
        ..remove('recurring_occurrences')
        ..remove('loans')
        ..remove('loan_payments');
      final backup = BackupFile.decode(
        sampleBackup(schemaVersion: 1, tables: tables),
        appSchemaVersion: 8,
      );
      expect(backup.tables.containsKey('savings_goals'), isFalse);
      // A backup from before remittances/tasks existed restores with
      // those tables empty (the restore empties tables missing from
      // the file).
      expect(backup.tables.containsKey('remittances'), isFalse);
      expect(backup.tables.containsKey('tasks'), isFalse);
      // A backup from before work existed restores with it empty.
      expect(backup.tables.containsKey('work_entries'), isFalse);
      expect(backup.tables.containsKey('work_receipts'), isFalse);
      // A backup from before recurring existed restores with it empty.
      expect(backup.tables.containsKey('recurring_rules'), isFalse);
      expect(backup.tables.containsKey('recurring_occurrences'), isFalse);
    });

    test('refuses a backup from a newer database version', () {
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 5),
          appSchemaVersion: 4,
        ),
        throwsA(isA<BackupException>()),
      );
    });

    test('refuses a newer backup format version', () {
      expect(
        () => BackupFile.decode(
          sampleBackup(formatVersion: BackupFile.formatVersion + 1),
          appSchemaVersion: 4,
        ),
        throwsA(isA<BackupException>()),
      );
    });

    test('refuses files that are not our backup', () {
      expect(
        () => BackupFile.decode('not json', appSchemaVersion: 4),
        throwsA(isA<BackupException>()),
      );
      expect(
        () => BackupFile.decode('{"app": "Other"}', appSchemaVersion: 4),
        throwsA(isA<BackupException>()),
      );
      expect(
        () => BackupFile.decode('[1, 2]', appSchemaVersion: 4),
        throwsA(isA<BackupException>()),
      );
    });

    test('refuses a backup missing a required table', () {
      final tables = sampleTables()..remove('transactions');
      expect(
        () => BackupFile.decode(
          sampleBackup(tables: tables),
          appSchemaVersion: 4,
        ),
        throwsA(isA<BackupException>()),
      );
    });

    test('refuses unknown tables and columns', () {
      final withTable = sampleTables();
      withTable['schema_migrations'] = [
        {'version': 99},
      ];
      expect(
        () => BackupFile.decode(
          sampleBackup(tables: withTable),
          appSchemaVersion: 4,
        ),
        throwsA(isA<BackupException>()),
      );

      final withColumn = sampleTables();
      withColumn['accounts'] = [
        {'id': 1, 'name': 'Cash', 'evil': 'DROP TABLE accounts'},
      ];
      expect(
        () => BackupFile.decode(
          sampleBackup(tables: withColumn),
          appSchemaVersion: 4,
        ),
        throwsA(isA<BackupException>()),
      );
    });

    test('refuses non-SQLite values', () {
      for (final badValue in [
        true,
        [1],
        {'a': 1},
      ]) {
        final tables = sampleTables();
        tables['app_settings'] = [
          {'key': 'currency', 'value': badValue},
        ];
        expect(
          () => BackupFile.decode(
            sampleBackup(tables: tables),
            appSchemaVersion: 4,
          ),
          throwsA(isA<BackupException>()),
          reason: 'value: $badValue',
        );
      }
    });
  });

  // Audit 2026-12-20: a damaged/hand-edited backup must never poison
  // the database (text or decimals in money columns crash reads).
  test('refuses poisoned values that would crash the app later', () {
    final cases =
        <String, void Function(Map<String, List<Map<String, Object?>>>)>{
          'decimal money': (t) =>
              t['transactions']!.single['amount_minor'] = 100.5,
          'text money': (t) =>
              t['accounts']!.single['opening_balance_minor'] = 'lots',
          'negative amount': (t) =>
              t['transactions']!.single['amount_minor'] = -5,
          'fake date': (t) =>
              t['transactions']!.single['occurred_on'] = '2026-02-30',
          'bad type code': (t) => t['transactions']!.single['type'] = 'gift',
          'missing id': (t) => t['accounts']!.single.remove('id'),
          'flag not 0/1': (t) => t['accounts']!.single['is_archived'] = 7,
          'unknown setting key': (t) =>
              t['app_settings']!.single['key'] = 'evil_key',
          'transfer without destination': (t) {
            t['transactions']!.single['type'] = 'transfer';
            t['transactions']!.single['category_id'] = null;
          },
        };
    for (final entry in cases.entries) {
      final tables = sampleTables();
      entry.value(tables);
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 6, tables: tables),
          appSchemaVersion: 6,
        ),
        throwsA(isA<BackupException>()),
        reason: entry.key,
      );
    }
  });

  test('refuses a v7 backup that is missing the work tables', () {
    for (final missing in ['work_entries', 'work_receipts']) {
      final tables = sampleTables()..remove(missing);
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 7, tables: tables),
          appSchemaVersion: 7,
        ),
        throwsA(isA<BackupException>()),
        reason: missing,
      );
    }
  });

  // Regression 2026-12-24: duty_slip_employee_name was written to
  // app_settings but missing from the backup validator, so a real
  // backup exported on the phone could not be restored.
  test('every app_settings key the app writes round-trips', () {
    final tables = sampleTables();
    tables['app_settings'] = [
      {'key': SettingKeys.currency, 'value': 'QAR'},
      {'key': SettingKeys.savingsRemindersEnabled, 'value': '1'},
      {'key': SettingKeys.savingsReminderTime, 'value': '09:00'},
      {'key': SettingKeys.dutySlipEmployeeName, 'value': 'Nazrul'},
      {'key': SettingKeys.appTheme, 'value': 'gold'},
      {'key': SettingKeys.appLanguage, 'value': 'bn'},
    ];
    // Guard: this test must cover every known key, so a future key
    // added to SettingKeys.all fails here until it is exercised.
    expect(
      tables['app_settings']!.map((row) => row['key']).toSet(),
      SettingKeys.all,
    );
    final text = BackupFile.encode(
      exportedAt: DateTime.utc(2026, 12, 24, 19, 27),
      databaseSchemaVersion: 10,
      tables: tables,
    );
    final backup = BackupFile.decode(text, appSchemaVersion: 10);
    expect(backup.tables['app_settings'], hasLength(6));
    expect(backup.tables['app_settings']![3]['value'], 'Nazrul');
  });

  test('refuses unknown or poisoned app_settings values', () {
    final cases = <String, Map<String, Object?>>{
      'unknown key': {'key': 'evil_key', 'value': 'x'},
      'bad currency': {'key': SettingKeys.currency, 'value': 'QATAR!'},
      'bad enabled flag': {
        'key': SettingKeys.savingsRemindersEnabled,
        'value': 'yes',
      },
      'bad reminder time': {
        'key': SettingKeys.savingsReminderTime,
        'value': '24:00',
      },
      'bad theme': {'key': SettingKeys.appTheme, 'value': 'pink'},
      'bad language': {'key': SettingKeys.appLanguage, 'value': 'fr'},
      'name too long': {
        'key': SettingKeys.dutySlipEmployeeName,
        'value': 'x' * 201,
      },
    };
    for (final entry in cases.entries) {
      final tables = sampleTables();
      tables['app_settings'] = [entry.value];
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 10, tables: tables),
          appSchemaVersion: 10,
        ),
        throwsA(isA<BackupException>()),
        reason: entry.key,
      );
    }
  });

  test('refuses poisoned work rows', () {
    final cases =
        <String, void Function(Map<String, List<Map<String, Object?>>>)>{
          'received over promised': (t) =>
              t['work_entries']!.single['received_minor'] = 80000,
          'extra without person': (t) =>
              t['work_entries']!.single['person_name'] = null,
          'bad kind': (t) => t['work_entries']!.single['kind'] = 'gig',
          'receipt account without transaction': (t) =>
              t['work_receipts']!.single['account_id'] = 1,
          'receipt amount zero': (t) =>
              t['work_receipts']!.single['amount_minor'] = 0,
        };
    for (final entry in cases.entries) {
      final tables = sampleTables();
      entry.value(tables);
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 7, tables: tables),
          appSchemaVersion: 7,
        ),
        throwsA(isA<BackupException>()),
        reason: entry.key,
      );
    }
  });

  test('refuses a v8 backup that is missing the recurring tables', () {
    for (final missing in ['recurring_rules', 'recurring_occurrences']) {
      final tables = sampleTables()..remove(missing);
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 8, tables: tables),
          appSchemaVersion: 8,
        ),
        throwsA(isA<BackupException>()),
        reason: missing,
      );
    }
  });

  test('refuses poisoned recurring rows', () {
    final cases =
        <String, void Function(Map<String, List<Map<String, Object?>>>)>{
          'bad kind': (t) => t['recurring_rules']!.single['kind'] = 'gift',
          'zero amount': (t) =>
              t['recurring_rules']!.single['amount_minor'] = 0,
          'day 32': (t) => t['recurring_rules']!.single['day_of_month'] = 32,
          'remind 31': (t) =>
              t['recurring_rules']!.single['remind_days_before'] = 31,
          'bad period': (t) =>
              t['recurring_occurrences']!.single['period'] = '2026-13',
          'bad status': (t) =>
              t['recurring_occurrences']!.single['status'] = 'posted',
          // Confirmed without its transaction (or pending with one)
          // could post a month twice after a restore.
          'confirmed without transaction': (t) =>
              t['recurring_occurrences']!.single['status'] = 'confirmed',
          'pending with transaction': (t) =>
              t['recurring_occurrences']!.single['transaction_id'] = 1,
          'skipped with snooze': (t) {
            t['recurring_occurrences']!.single['status'] = 'skipped';
            t['recurring_occurrences']!.single['snoozed_until'] = '2026-12-24';
          },
        };
    for (final entry in cases.entries) {
      final tables = sampleTables();
      entry.value(tables);
      expect(
        () => BackupFile.decode(
          sampleBackup(schemaVersion: 8, tables: tables),
          appSchemaVersion: 8,
        ),
        throwsA(isA<BackupException>()),
        reason: entry.key,
      );
    }
  });

  test('refuses a v6 backup that is missing the tasks table', () {
    final tables = sampleTables()..remove('tasks');
    expect(
      () => BackupFile.decode(
        sampleBackup(schemaVersion: 6, tables: tables),
        appSchemaVersion: 6,
      ),
      throwsA(isA<BackupException>()),
    );
  });

  test('refuses an absurdly large backup text', () {
    expect(
      () => BackupFile.decode(
        'x' * (BackupFile.maxBackupTextLength + 1),
        appSchemaVersion: 6,
      ),
      throwsA(isA<BackupException>()),
    );
  });

  group('BackupFile.fileNameFor', () {
    test('builds a sortable timestamped name', () {
      expect(
        BackupFile.fileNameFor(DateTime(2026, 1, 2, 3, 4, 5)),
        'my_life_os_backup_20260102_030405.json',
      );
      expect(
        BackupFile.isBackupFileName('my_life_os_backup_20260102_030405.json'),
        isTrue,
      );
      expect(BackupFile.isBackupFileName('notes.json'), isFalse);
      expect(
        BackupFile.isBackupFileName('my_life_os_backup_20260102.json.tmp'),
        isFalse,
      );
    });
  });
}
