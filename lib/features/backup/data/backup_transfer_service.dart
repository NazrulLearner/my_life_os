import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/backup_file.dart';

/// How a share-sheet attempt ended, in words the screen can act on.
enum BackupShareOutcome { shared, dismissed, unavailable }

/// How a "save a copy outside the app" attempt ended.
enum BackupSaveOutcome { saved, cancelled }

/// Everything the Android share sheet needs for one backup file.
///
/// Kept as a plain value so the filename and MIME type can be unit
/// tested without opening a real share sheet. `application/json` is
/// what lets Google Drive, email and WhatsApp accept the file as a
/// document instead of guessing from the extension.
class BackupSharePlan {
  const BackupSharePlan({
    required this.file,
    required this.fileName,
    required this.mimeType,
    required this.title,
    required this.subject,
  });

  factory BackupSharePlan.forFile(File file) {
    final name = p.basename(file.path);
    if (!name.toLowerCase().endsWith('.json')) {
      throw const BackupException(
        'Only a My Life OS backup (.json) file can be shared.',
      );
    }
    return BackupSharePlan(
      file: file,
      fileName: name,
      mimeType: 'application/json',
      title: 'Share My Life OS backup',
      subject: 'My Life OS backup $name',
    );
  }

  final File file;
  final String fileName;
  final String mimeType;
  final String title;
  final String subject;
}

/// A backup file the person picked from outside the backup folder,
/// copied into the app cache so the normal restore flow can read it.
///
/// The copy is plaintext personal data, so [delete] it as soon as the
/// restore flow finishes, however it finishes.
class ImportedBackupFile {
  const ImportedBackupFile({required this.file, required this.displayName});

  final File file;

  /// The name the file had where the person picked it from (the cache
  /// copy has a generated name, so dialogs show this instead).
  final String displayName;

  Future<void> delete() async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Already gone or locked; the cache is cleared by Android
      // eventually, and failing here must not mask the restore result.
    }
  }
}

/// One picked file, before it is staged. Abstracted so tests can feed
/// in streams without a real file picker.
class PickedBackupSource {
  const PickedBackupSource({
    required this.name,
    required this.sizeBytes,
    required this.openRead,
  });

  final String name;

  /// Size the picker reported, if it reported one. Checked before a
  /// single byte is read, so a huge file is refused up front.
  final int? sizeBytes;

  final Stream<List<int>> Function() openRead;
}

/// Shares backup files out (Drive / WhatsApp / email — his choice in
/// the Android share sheet) and imports a backup picked from anywhere.
///
/// Import does NOT restore anything by itself: it only stages a checked
/// copy in the app cache. The screen then runs the exact same
/// preview -> confirm -> safety backup -> restore flow as a file from
/// the backup folder, so there is only one restore path to trust.
class BackupTransferService {
  BackupTransferService({
    Future<PickedBackupSource?> Function()? pickSource,
    Future<BackupShareOutcome> Function(BackupSharePlan plan)? sharePlan,
    Future<Uri?> Function(File file, String fileName)? saveCopy,
    Future<Directory> Function()? cacheDirectory,
    this.maxImportBytes = BackupFile.maxBackupTextLength,
  }) : _pickSource = pickSource ?? _pickWithFilePicker,
       _sharePlan = sharePlan ?? _shareWithSharePlus,
       _saveCopy = saveCopy ?? _saveWithFilePicker,
       _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  final Future<PickedBackupSource?> Function() _pickSource;
  final Future<BackupShareOutcome> Function(BackupSharePlan plan) _sharePlan;
  final Future<Uri?> Function(File file, String fileName) _saveCopy;
  final Future<Directory> Function() _cacheDirectory;

  /// Hard cap on an imported file, enforced from the picker-reported
  /// size first and again while streaming, so an oversized file is
  /// never read whole into memory.
  final int maxImportBytes;

  Future<BackupShareOutcome> shareBackup(File file) =>
      _sharePlan(BackupSharePlan.forFile(file));

  /// Saves a copy OUTSIDE the app folder via the system save dialog
  /// (Downloads by default on Android). This copy survives the app
  /// being uninstalled — backups kept only in the app folder do not,
  /// which is exactly how data was lost on 2026-12-28 when
  /// `flutter install` uninstalled the app first. Uses the Storage
  /// Access Framework, so no broad storage permission is needed.
  Future<BackupSaveOutcome> saveBackupCopy(File file) async {
    final plan = BackupSharePlan.forFile(file); // validates .json name
    if (!await file.exists()) {
      throw const BackupException(
        'That backup file is no longer there. Export a new backup.',
      );
    }
    final saved = await _saveCopy(file, plan.fileName);
    return saved == null
        ? BackupSaveOutcome.cancelled
        : BackupSaveOutcome.saved;
  }

  /// Opens the picker and stages the chosen file in the app cache.
  ///
  /// Returns null when the person cancels — nothing changes. Throws
  /// [BackupException] with a plain-words message for a wrong file
  /// type, an oversized file, or a file that cannot be read.
  Future<ImportedBackupFile?> pickBackupFile() async {
    final source = await _pickSource();
    if (source == null) return null;
    return stagePickedBackup(source);
  }

  /// Copies a picked file into the app cache with the size cap applied
  /// while streaming. Visible for tests; the screen uses
  /// [pickBackupFile].
  Future<ImportedBackupFile> stagePickedBackup(
    PickedBackupSource source,
  ) async {
    final displayName = p.basename(source.name);
    if (!displayName.toLowerCase().endsWith('.json')) {
      throw const BackupException(
        'That is not a backup file. Pick a My Life OS backup (.json) '
        'file. Nothing was restored.',
      );
    }
    final reportedSize = source.sizeBytes;
    if (reportedSize != null && reportedSize > maxImportBytes) {
      throw const BackupException(
        'This file is too large to be a My Life OS backup. '
        'Nothing was restored.',
      );
    }
    if (reportedSize == 0) {
      throw const BackupException(
        'That file is empty, so it cannot be a backup. '
        'Nothing was restored.',
      );
    }

    final cache = await _cacheDirectory();
    final folder = Directory(p.join(cache.path, 'backup_import'));
    await folder.create(recursive: true);
    // Generated name only: the picked name never becomes a path, so a
    // hostile name cannot write outside the cache folder.
    final staged = File(
      p.join(
        folder.path,
        'import_${DateTime.now().microsecondsSinceEpoch}.json',
      ),
    );

    var total = 0;
    IOSink? sink;
    try {
      sink = staged.openWrite();
      await for (final chunk in source.openRead()) {
        total += chunk.length;
        if (total > maxImportBytes) {
          throw const BackupException(
            'This file is too large to be a My Life OS backup. '
            'Nothing was restored.',
          );
        }
        sink.add(chunk);
      }
      await sink.flush();
      await sink.close();
      sink = null;
    } on BackupException {
      await _discard(sink, staged);
      rethrow;
    } catch (_) {
      await _discard(sink, staged);
      throw const BackupException(
        'That file could not be read. If it is in Google Drive, '
        'download it to the phone first, then try again. '
        'Nothing was restored.',
      );
    }
    if (total == 0) {
      await _discard(null, staged);
      throw const BackupException(
        'That file is empty, so it cannot be a backup. '
        'Nothing was restored.',
      );
    }
    return ImportedBackupFile(file: staged, displayName: displayName);
  }

  Future<void> _discard(IOSink? sink, File staged) async {
    try {
      await sink?.close();
    } catch (_) {
      // Best effort; the delete below is what matters.
    }
    try {
      if (await staged.exists()) await staged.delete();
    } on FileSystemException {
      // Cache file; Android clears it eventually.
    }
  }

  static Future<PickedBackupSource?> _pickWithFilePicker() async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Pick a My Life OS backup',
      type: FileType.custom,
      allowedExtensions: const ['json'],
    );
    if (picked == null) return null; // Person cancelled.
    int? size = picked.lengthSync();
    size ??= await picked.length();
    return PickedBackupSource(
      name: picked.name,
      sizeBytes: size,
      openRead: picked.readAsByteStream,
    );
  }

  static Future<Uri?> _saveWithFilePicker(File file, String fileName) async {
    if (FilePicker.supportsSaveFileFromStream) {
      return FilePicker.saveFileFromStream(
        fileName: fileName,
        mimeType: 'application/json',
        dialogTitle: 'Save backup copy (Downloads)',
        data: file.openRead().map(Uint8List.fromList),
      );
    }
    return FilePicker.saveFile(
      fileName: fileName,
      mimeType: 'application/json',
      dialogTitle: 'Save backup copy (Downloads)',
      bytes: await file.readAsBytes(),
    );
  }

  static Future<BackupShareOutcome> _shareWithSharePlus(
    BackupSharePlan plan,
  ) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        title: plan.title,
        subject: plan.subject,
        files: [
          XFile(plan.file.path, name: plan.fileName, mimeType: plan.mimeType),
        ],
        fileNameOverrides: [plan.fileName],
      ),
    );
    return switch (result.status) {
      ShareResultStatus.success => BackupShareOutcome.shared,
      ShareResultStatus.dismissed => BackupShareOutcome.dismissed,
      ShareResultStatus.unavailable => BackupShareOutcome.unavailable,
    };
  }
}
