import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/app_database.dart';
import 'package:my_life_os/features/backup/data/backup_repository.dart';
import 'package:my_life_os/features/backup/domain/backup_encryption.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';

void main() {
  const password = 'correct horse battery';
  final plainBackup = BackupFile.encode(
    exportedAt: DateTime.utc(2026, 12, 25, 5),
    databaseSchemaVersion: 1,
    tables: const {
      'app_settings': [],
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
      'categories': [],
      'transactions': [],
    },
  );

  group('BackupEncryption', () {
    test('round-trip: encrypted backup decrypts to the same JSON', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);

      expect(BackupEncryption.isEncrypted(envelope), isTrue);
      // The data itself must not be readable in the file.
      expect(envelope.contains('Cash'), isFalse);
      expect(envelope.contains(password), isFalse);

      final opened = await BackupEncryption.decrypt(envelope, password);
      expect(opened, plainBackup);
    });

    test('envelope carries format, version and KDF parameters', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);
      final root = jsonDecode(envelope) as Map;

      expect(root['format'], 'my_life_os_backup_encrypted');
      expect(root['version'], 1);
      expect((root['kdf'] as Map)['name'], 'PBKDF2-HMAC-SHA256');
      expect((root['kdf'] as Map)['iterations'], 200000);
      expect(base64Decode((root['kdf'] as Map)['salt'] as String).length, 16);
      expect((root['cipher'] as Map)['name'], 'AES-256-GCM');
      expect(
        base64Decode((root['cipher'] as Map)['nonce'] as String).length,
        12,
      );
    });

    test('two encryptions differ (random salt and nonce)', () async {
      final first = await BackupEncryption.encrypt(plainBackup, password);
      final second = await BackupEncryption.encrypt(plainBackup, password);
      expect(first, isNot(second));
    });

    test('wrong password is refused with a plain message', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);

      await expectLater(
        BackupEncryption.decrypt(envelope, 'wrong password'),
        throwsA(
          isA<BackupException>().having(
            (error) => error.message,
            'message',
            contains('Wrong password'),
          ),
        ),
      );
    });

    test('tampered ciphertext is refused', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);
      final root = jsonDecode(envelope) as Map<String, Object?>;
      final sealed = base64Decode(root['ciphertext'] as String);
      sealed[0] ^= 0xff;
      root['ciphertext'] = base64Encode(sealed);

      await expectLater(
        BackupEncryption.decrypt(jsonEncode(root), password),
        throwsA(isA<BackupException>()),
      );
    });

    test('tampered KDF parameters are refused', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);
      final root = jsonDecode(envelope) as Map<String, Object?>;
      // Weakening the iteration count must not open the file (the
      // derived key changes, so authentication fails) and an absurd
      // count is refused before any work is done.
      (root['kdf'] as Map)['iterations'] = 10000;
      await expectLater(
        BackupEncryption.decrypt(jsonEncode(root), password),
        throwsA(isA<BackupException>()),
      );
      (root['kdf'] as Map)['iterations'] = 999999999;
      await expectLater(
        BackupEncryption.decrypt(jsonEncode(root), password),
        throwsA(
          isA<BackupException>().having(
            (error) => error.message,
            'message',
            contains('damaged'),
          ),
        ),
      );
    });

    test('damaged or foreign envelopes are refused', () async {
      for (final text in [
        'not json',
        '{}',
        '{"format":"my_life_os_backup_encrypted"}',
        '{"format":"my_life_os_backup_encrypted","version":99,'
            '"kdf":{"name":"PBKDF2-HMAC-SHA256","iterations":200000,'
            '"salt":"AAAAAAAAAAAAAAAAAAAAAA=="},'
            '"cipher":{"name":"AES-256-GCM","nonce":"AAAAAAAAAAAAAAAA"},'
            '"ciphertext":"AAAAAAAAAAAAAAAAAAAAAAAA"}',
        '{"format":"my_life_os_backup_encrypted","version":1,'
            '"kdf":{"name":"PBKDF2-HMAC-SHA256","iterations":200000,'
            '"salt":"!!!not-base64!!!"},'
            '"cipher":{"name":"AES-256-GCM","nonce":"AAAAAAAAAAAAAAAA"},'
            '"ciphertext":"AAAAAAAAAAAAAAAAAAAAAAAA"}',
      ]) {
        await expectLater(
          BackupEncryption.decrypt(text, password),
          throwsA(isA<BackupException>()),
          reason: text,
        );
      }
    });

    test('plain backup is not mistaken for encrypted', () {
      expect(BackupEncryption.isEncrypted(plainBackup), isFalse);
      expect(BackupEncryption.isEncrypted('not json'), isFalse);
    });
  });

  group('repository preview with password', () {
    late Directory tempDir;
    late BackupRepository repository;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('backup_enc_test');
      repository = BackupRepository(
        AppDatabase.instance,
        folder: () async => tempDir,
      );
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Future<File> writeBackup(String name, String content) async {
      final file = File('${tempDir.path}/$name');
      await file.writeAsString(content);
      return file;
    }

    test('plain backup previews exactly as before', () async {
      final file = await writeBackup(
        'my_life_os_backup_20261225_050000.json',
        plainBackup,
      );
      final preview = await repository.previewBackup(file);
      expect(preview.totalRows, 1);
    });

    test('encrypted backup asks for a password, then previews', () async {
      final envelope = await BackupEncryption.encrypt(plainBackup, password);
      final file = await writeBackup(
        'my_life_os_backup_20261225_050100.json',
        envelope,
      );

      await expectLater(
        repository.previewBackup(file),
        throwsA(isA<BackupPasswordRequiredException>()),
      );
      await expectLater(
        repository.previewBackup(file, password: 'wrong password'),
        throwsA(isA<BackupException>()),
      );
      final preview = await repository.previewBackup(file, password: password);
      expect(preview.totalRows, 1);
      expect(preview.exportedAt, DateTime.utc(2026, 12, 25, 5));
    });

    test('list flags encrypted backups as password protected', () async {
      await writeBackup('my_life_os_backup_20261225_050000.json', plainBackup);
      await writeBackup(
        'my_life_os_backup_20261225_050100.json',
        await BackupEncryption.encrypt(plainBackup, password),
      );

      final listed = await repository.listBackups();
      expect(listed.length, 2);
      final protected = listed.singleWhere(
        (info) => info.name.endsWith('050100.json'),
      );
      expect(protected.isPasswordProtected, isTrue);
      expect(protected.recordCount, isNull);
      final plain = listed.singleWhere(
        (info) => info.name.endsWith('050000.json'),
      );
      expect(plain.isPasswordProtected, isFalse);
      expect(plain.recordCount, 1);
    });
  });
}
