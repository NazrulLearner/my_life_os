import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/backup_repository.dart';
import '../../data/backup_transfer_service.dart';

final backupRepositoryProvider = Provider<BackupRepository>((ref) {
  return BackupRepository(ref.watch(appDatabaseProvider));
});

/// Share-sheet export and pick-a-file import for backups.
final backupTransferServiceProvider = Provider<BackupTransferService>((ref) {
  return BackupTransferService();
});

/// Backup files in the backup folder, newest first.
final backupFilesProvider = FutureProvider.autoDispose<List<BackupFileInfo>>((
  ref,
) {
  return ref.watch(backupRepositoryProvider).listBackups();
});

/// The folder backup files are written to, shown on the Backup screen so
/// the person knows where to copy files from or to.
final backupFolderPathProvider = FutureProvider.autoDispose<String>((
  ref,
) async {
  final folder = await ref.watch(backupRepositoryProvider).backupFolder();
  return folder.path;
});
