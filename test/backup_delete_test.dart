import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/app_database.dart';
import 'package:my_life_os/features/backup/data/backup_repository.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';

void main() {
  late Directory tempDir;
  late Directory backupsDir;
  late BackupRepository repository;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('backup_delete_test');
    backupsDir = Directory('${tempDir.path}/backups');
    await backupsDir.create(recursive: true);
    repository = BackupRepository(
      AppDatabase.instance,
      folder: () async => backupsDir,
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  Future<File> makeBackup(
    String name, {
    required DateTime modified,
    String content = '{}',
    Directory? inDir,
  }) async {
    final file = File('${(inDir ?? backupsDir).path}/$name');
    await file.writeAsString(content);
    await file.setLastModified(modified);
    return file;
  }

  String nameFor(int day) =>
      'my_life_os_backup_202612${day.toString().padLeft(2, '0')}_050000.json';

  test('delete removes only the target backup', () async {
    final old = await makeBackup(nameFor(20), modified: DateTime(2026, 12, 20));
    final kept = await makeBackup(
      nameFor(21),
      modified: DateTime(2026, 12, 21),
    );

    await repository.deleteBackup(old);

    expect(await old.exists(), isFalse);
    expect(await kept.exists(), isTrue);
    final listed = await repository.listBackups();
    expect(listed.map((info) => info.name), [nameFor(21)]);
  });

  test('delete refuses a backup-named file outside the folder', () async {
    final outside = await makeBackup(
      nameFor(20),
      modified: DateTime(2026, 12, 20),
      inDir: tempDir,
    );

    await expectLater(
      repository.deleteBackup(outside),
      throwsA(isA<BackupException>()),
    );
    expect(await outside.exists(), isTrue);
  });

  test('delete refuses a non-backup file inside the folder', () async {
    final other = await makeBackup(
      'notes.json',
      modified: DateTime(2026, 12, 20),
    );

    await expectLater(
      repository.deleteBackup(other),
      throwsA(isA<BackupException>()),
    );
    expect(await other.exists(), isTrue);
  });

  test('delete refuses a backup in a subfolder of the folder', () async {
    final sub = Directory('${backupsDir.path}/sub');
    await sub.create();
    final nested = await makeBackup(
      nameFor(20),
      modified: DateTime(2026, 12, 20),
      inDir: sub,
    );

    await expectLater(
      repository.deleteBackup(nested),
      throwsA(isA<BackupException>()),
    );
    expect(await nested.exists(), isTrue);
  });

  test('delete of a missing file says so plainly', () async {
    final missing = File('${backupsDir.path}/${nameFor(20)}');
    await expectLater(
      repository.deleteBackup(missing),
      throwsA(
        isA<BackupException>().having(
          (e) => e.message,
          'message',
          contains('could not be found'),
        ),
      ),
    );
  });

  test('bulk delete keeps the latest 3 by modified time', () async {
    final files = <File>[];
    for (var day = 18; day <= 23; day++) {
      files.add(
        await makeBackup(nameFor(day), modified: DateTime(2026, 12, day)),
      );
    }

    final deleted = await repository.deleteOldBackups();

    expect(deleted.map((f) => f.path.split('/').last).toSet(), {
      nameFor(18),
      nameFor(19),
      nameFor(20),
    });
    for (final file in files.take(3)) {
      expect(await file.exists(), isFalse);
    }
    for (final file in files.skip(3)) {
      expect(await file.exists(), isTrue);
    }
    final listed = await repository.listBackups();
    expect(listed.map((info) => info.name), [
      nameFor(23),
      nameFor(22),
      nameFor(21),
    ]);
  });

  test('bulk delete with 3 or fewer backups deletes nothing', () async {
    await makeBackup(nameFor(22), modified: DateTime(2026, 12, 22));
    await makeBackup(nameFor(23), modified: DateTime(2026, 12, 23));

    expect(await repository.deleteOldBackups(), isEmpty);
    expect((await repository.listBackups()).length, 2);
  });

  test('list shows record count when readable, null when damaged', () async {
    final valid = BackupFile.encode(
      exportedAt: DateTime.utc(2026, 12, 23),
      databaseSchemaVersion: 10,
      tables: {
        'app_settings': [
          {'key': 'currency', 'value': 'QAR', 'updated_at': '2026-12-23'},
        ],
        'accounts': [
          {'id': 1},
          {'id': 2},
        ],
        'categories': [],
        'transactions': [],
      },
    );
    await makeBackup(
      nameFor(23),
      modified: DateTime(2026, 12, 23),
      content: valid,
    );
    await makeBackup(
      nameFor(22),
      modified: DateTime(2026, 12, 22),
      content: 'not json at all',
    );

    final listed = await repository.listBackups();
    expect(listed[0].recordCount, 3);
    expect(listed[1].recordCount, isNull);
  });
}
