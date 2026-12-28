import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/app_database.dart';
import 'package:my_life_os/features/backup/data/backup_repository.dart';
import 'package:my_life_os/features/backup/data/backup_transfer_service.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';

String validBackupText({int schemaVersion = 8}) {
  return BackupFile.encode(
    exportedAt: DateTime.utc(2026, 12, 21),
    databaseSchemaVersion: schemaVersion,
    tables: {
      'app_settings': [
        {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-21'},
      ],
      'accounts': [
        {
          'id': 1,
          'name': 'Cash',
          'type': 'cash',
          'currency_code': 'QAR',
          'opening_balance_minor': 5000,
          'is_archived': 0,
          'created_at': '2026-12-21',
          'updated_at': '2026-12-21',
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
      'transactions': [],
      'budgets': [],
      'savings_goals': [],
      'savings_allocations': [],
      'remittances': [],
      'tasks': [],
      'work_entries': [],
      'work_receipts': [],
      'recurring_rules': [],
      'recurring_occurrences': [],
    },
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('backup_transfer_test');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  BackupTransferService service({
    Future<PickedBackupSource?> Function()? pickSource,
    Future<BackupShareOutcome> Function(BackupSharePlan plan)? sharePlan,
    Future<Uri?> Function(File file, String fileName)? saveCopy,
    int maxImportBytes = BackupFile.maxBackupTextLength,
  }) {
    return BackupTransferService(
      pickSource: pickSource,
      sharePlan: sharePlan,
      saveCopy: saveCopy,
      cacheDirectory: () async => tempDir,
      maxImportBytes: maxImportBytes,
    );
  }

  PickedBackupSource source(
    String name,
    List<int> bytes, {
    int? sizeBytes,
    bool reportSize = true,
  }) {
    return PickedBackupSource(
      name: name,
      sizeBytes: reportSize ? (sizeBytes ?? bytes.length) : null,
      openRead: () => Stream.value(bytes),
    );
  }

  group('share plan', () {
    test('keeps the backup filename and uses application/json', () {
      final plan = BackupSharePlan.forFile(
        File('/backups/my_life_os_backup_20261221_120000.json'),
      );
      expect(plan.fileName, 'my_life_os_backup_20261221_120000.json');
      expect(plan.mimeType, 'application/json');
      expect(plan.subject, contains(plan.fileName));
    });

    test('refuses to share a non-backup file', () {
      expect(
        () => BackupSharePlan.forFile(File('/backups/photo.jpg')),
        throwsA(isA<BackupException>()),
      );
    });

    test('shareBackup hands the plan to the share sheet', () async {
      BackupSharePlan? seen;
      final outcome = await service(
        sharePlan: (plan) async {
          seen = plan;
          return BackupShareOutcome.dismissed;
        },
      ).shareBackup(File('/backups/my_life_os_backup_20261221_120000.json'));
      expect(outcome, BackupShareOutcome.dismissed);
      expect(seen?.mimeType, 'application/json');
    });
  });

  group('import staging', () {
    test('picker cancel returns null and stages nothing', () async {
      final imported = await service(pickSource: () async => null)
          .pickBackupFile();
      expect(imported, isNull);
      expect(Directory('${tempDir.path}/backup_import').existsSync(), isFalse);
    });

    test('stages a picked backup in cache under a generated name', () async {
      final bytes = utf8.encode(validBackupText());
      final imported = await service(
        pickSource: () async =>
            source('my_life_os_backup_20261221_120000.json', bytes),
      ).pickBackupFile();
      expect(imported, isNotNull);
      expect(imported!.displayName, 'my_life_os_backup_20261221_120000.json');
      expect(imported.file.path, startsWith(tempDir.path));
      expect(await imported.file.readAsBytes(), bytes);
      await imported.delete();
      expect(await imported.file.exists(), isFalse);
    });

    test('a hostile picked name never becomes a path', () async {
      final imported = await service().stagePickedBackup(
        source('../../evil.json', utf8.encode(validBackupText())),
      );
      expect(imported.displayName, 'evil.json');
      expect(imported.file.path, startsWith(tempDir.path));
      expect(imported.file.path, isNot(contains('evil')));
    });

    test('wrong file type is refused in plain words', () async {
      await expectLater(
        service().stagePickedBackup(source('photo.jpg', [1, 2, 3])),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains('not a backup file'),
          ),
        ),
      );
    });

    test('reported oversize is refused before reading a byte', () async {
      var listened = false;
      final big = PickedBackupSource(
        name: 'big.json',
        sizeBytes: 101,
        openRead: () {
          listened = true;
          return const Stream.empty();
        },
      );
      await expectLater(
        service(maxImportBytes: 100).stagePickedBackup(big),
        throwsA(isA<BackupException>()),
      );
      expect(listened, isFalse);
    });

    test('streamed oversize is refused and the copy deleted', () async {
      final bytes = List<int>.filled(200, 65);
      await expectLater(
        service(maxImportBytes: 100)
            .stagePickedBackup(source('big.json', bytes, reportSize: false)),
        throwsA(isA<BackupException>()),
      );
      final folder = Directory('${tempDir.path}/backup_import');
      expect(folder.listSync(), isEmpty);
    });

    test('empty and unreadable files are refused, copy deleted', () async {
      await expectLater(
        service().stagePickedBackup(source('empty.json', [])),
        throwsA(isA<BackupException>()),
      );
      final broken = PickedBackupSource(
        name: 'broken.json',
        sizeBytes: 10,
        openRead: () => Stream.error(const FileSystemException('gone')),
      );
      await expectLater(
        service().stagePickedBackup(broken),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains('could not be read'),
          ),
        ),
      );
      final folder = Directory('${tempDir.path}/backup_import');
      expect(folder.listSync(), isEmpty);
    });
  });

  group('import uses the same restore validation', () {
    // previewBackup is the exact entry point the screen calls before
    // confirm/safety-backup/restore, for folder and import alike.
    final repository = BackupRepository(AppDatabase.instance);

    Future<ImportedBackupFile> stage(String text) {
      return service().stagePickedBackup(
        source('picked.json', utf8.encode(text)),
      );
    }

    test('a valid picked backup previews cleanly', () async {
      final imported = await stage(validBackupText());
      final preview = await repository.previewBackup(imported.file);
      expect(preview.totalRows, 3);
      await imported.delete();
    });

    test('poisoned picked backup is refused like a folder one', () async {
      final poisoned = validBackupText().replaceFirst(
        '"opening_balance_minor": 5000',
        '"opening_balance_minor": "lots"',
      );
      final imported = await stage(poisoned);
      await expectLater(
        repository.previewBackup(imported.file),
        throwsA(isA<BackupException>()),
      );
      await imported.delete();
    });

    test('newer-version picked backup says update the app', () async {
      final imported = await stage(validBackupText(schemaVersion: 99));
      await expectLater(
        repository.previewBackup(imported.file),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains('Update the app'),
          ),
        ),
      );
      await imported.delete();
    });

    test('non-JSON and non-text picked files are refused plainly', () async {
      final notJson = await stage('{"hello": true}');
      await expectLater(
        repository.previewBackup(notJson.file),
        throwsA(isA<BackupException>()),
      );
      await notJson.delete();

      final notText = await service().stagePickedBackup(
        source('photo.json', [0xFF, 0xD8, 0xFF, 0x00, 0x01]),
      );
      await expectLater(
        repository.previewBackup(notText.file),
        throwsA(
          isA<BackupException>().having(
            (e) => e.message,
            'message',
            contains('not a My Life OS backup'),
          ),
        ),
      );
      await notText.delete();
    });
  });
  group('save copy outside app (survives uninstall)', () {
    test('saved outcome and filename passed to saver', () async {
      final file = File('${tempDir.path}/my_life_os_backup_20261228.json')
        ..writeAsStringSync(validBackupText());
      String? seenName;
      final svc = service(
        saveCopy: (f, name) async {
          seenName = name;
          return Uri.parse('content://downloads/$name');
        },
      );
      expect(await svc.saveBackupCopy(file), BackupSaveOutcome.saved);
      expect(seenName, 'my_life_os_backup_20261228.json');
    });

    test('cancelled dialog reports cancelled, nothing thrown', () async {
      final file = File('${tempDir.path}/my_life_os_backup_x.json')
        ..writeAsStringSync(validBackupText());
      final svc = service(saveCopy: (f, name) async => null);
      expect(await svc.saveBackupCopy(file), BackupSaveOutcome.cancelled);
    });

    test('missing file and non-json refused plainly', () async {
      final svc = service(saveCopy: (f, name) async => Uri.parse('x'));
      await expectLater(
        svc.saveBackupCopy(File('${tempDir.path}/gone.json')),
        throwsA(isA<BackupException>()),
      );
      final txt = File('${tempDir.path}/notes.txt')..writeAsStringSync('hi');
      await expectLater(
        svc.saveBackupCopy(txt),
        throwsA(isA<BackupException>()),
      );
    });
  });
}
