import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/database/migrations.dart';
import '../domain/backup_encryption.dart';
import '../domain/backup_file.dart';

/// One backup file found in the backup folder.
class BackupFileInfo {
  const BackupFileInfo({
    required this.file,
    required this.modifiedAt,
    required this.sizeBytes,
    this.recordCount,
    this.isPasswordProtected = false,
  });

  final File file;
  final DateTime modifiedAt;
  final int sizeBytes;

  /// Records inside, when the file could be read; null for a damaged
  /// or unreadable file (the row then shows date and size only).
  final int? recordCount;

  /// True when the file is an encrypted envelope; the row then shows
  /// "Password protected" instead of a record count (the count is
  /// inside the encryption and cannot be read without the password).
  final bool isPasswordProtected;

  String get name => p.basename(file.path);
}

/// What an export produced, so the screen can tell the person where the
/// file went and how much data is in it.
class ExportResult {
  const ExportResult({
    required this.file,
    required this.totalRows,
    this.isPasswordProtected = false,
  });

  final File file;
  final int totalRows;
  final bool isPasswordProtected;
}

/// Exports all user data to a JSON file and restores it back.
///
/// Files live in a `backups` folder inside the app's external folder on
/// Android (`Android/data/<app>/files/backups`), which the person can see
/// with a file manager and copy to a computer or another phone. On other
/// platforms the app documents folder is used. Sharing a file out and
/// importing one picked from elsewhere live in
/// `backup_transfer_service.dart`; both end up back here, so there is
/// only one preview/restore path.
class BackupRepository {
  BackupRepository(this._appDatabase, {Future<Directory> Function()? folder})
    : _folderOverride = folder;

  final AppDatabase _appDatabase;

  /// Test seam: where the backup folder is. Null on the phone, where
  /// the folder comes from path_provider below.
  final Future<Directory> Function()? _folderOverride;

  Future<Directory> backupFolder() async {
    final override = _folderOverride;
    if (override != null) {
      final folder = await override();
      if (!await folder.exists()) {
        await folder.create(recursive: true);
      }
      return folder;
    }
    Directory base;
    try {
      // Android only; throws on other platforms.
      base =
          await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } on UnsupportedError {
      base = await getApplicationDocumentsDirectory();
    }
    final folder = Directory(p.join(base.path, 'backups'));
    if (!await folder.exists()) {
      await folder.create(recursive: true);
    }
    return folder;
  }

  /// Writes every user-data table to one JSON backup file.
  ///
  /// With a non-empty [password] the file is encrypted (see
  /// [BackupEncryption]); without one it is the plain JSON backup,
  /// exactly as before. The password is used once, here, and never
  /// stored.
  Future<ExportResult> exportBackup({DateTime? now, String? password}) async {
    final moment = now ?? DateTime.now();
    final db = await _appDatabase.database;

    final schemaVersion =
        Sqflite.firstIntValue(await db.rawQuery('PRAGMA user_version')) ?? 0;

    final tables = <String, List<Map<String, Object?>>>{};
    var totalRows = 0;
    // Read every table inside one transaction, so the backup is a
    // single consistent snapshot even if something writes mid-export.
    await db.transaction((txn) async {
      for (final table in BackupFile.tablesInRestoreOrder) {
        // A stable order keeps two exports of the same data identical.
        final orderBy = table == 'app_settings' ? 'key' : 'id';
        final rows = await txn.query(table, orderBy: orderBy);
        tables[table] = rows;
        totalRows += rows.length;
      }
    });

    final plainText = BackupFile.encode(
      exportedAt: moment,
      databaseSchemaVersion: schemaVersion,
      tables: tables,
    );
    final protected = password != null && password.isNotEmpty;
    final text = protected
        ? await BackupEncryption.encrypt(plainText, password)
        : plainText;

    final folder = await backupFolder();
    var file = File(p.join(folder.path, BackupFile.fileNameFor(moment)));
    // Two exports in the same second must not silently overwrite:
    // keep adding a suffix until the name is free.
    var suffix = 2;
    while (await file.exists()) {
      final name = BackupFile.fileNameFor(moment)
          .replaceFirst('.json', '_$suffix.json');
      file = File(p.join(folder.path, name));
      suffix++;
    }
    // Write to a temporary name first, then rename, so a half-written
    // file is never mistaken for a finished backup.
    final tempFile = File('${file.path}.tmp');
    await tempFile.writeAsString(text, flush: true);
    await tempFile.rename(file.path);

    return ExportResult(
      file: file,
      totalRows: totalRows,
      isPasswordProtected: protected,
    );
  }

  /// Backup files in the backup folder, newest first.
  Future<List<BackupFileInfo>> listBackups() async {
    final folder = await backupFolder();
    final infos = <BackupFileInfo>[];
    await for (final entity in folder.list()) {
      if (entity is! File) continue;
      // A leftover .tmp is a half-written export from a crash. It is
      // plaintext personal data that will never be listed or used,
      // so remove it instead of leaving it lying around.
      if (entity.path.endsWith('.json.tmp')) {
        try {
          await entity.delete();
        } on FileSystemException {
          // Locked or already gone; listing must still work.
        }
        continue;
      }
      if (!BackupFile.isBackupFileName(p.basename(entity.path))) continue;
      final stat = await entity.stat();
      final inspected = await _inspect(entity, stat.size);
      infos.add(
        BackupFileInfo(
          file: entity,
          modifiedAt: stat.modified,
          sizeBytes: stat.size,
          recordCount: inspected.recordCount,
          isPasswordProtected: inspected.isPasswordProtected,
        ),
      );
    }
    infos.sort((a, b) => b.modifiedAt.compareTo(a.modifiedAt));
    return infos;
  }

  /// Best-effort look inside a backup for the list row: record count
  /// for a plain backup, "password protected" for an encrypted one.
  /// Any problem reading the file means "unknown", never a failed
  /// listing.
  Future<({int? recordCount, bool isPasswordProtected})> _inspect(
    File file,
    int sizeBytes,
  ) async {
    const unknown = (recordCount: null, isPasswordProtected: false);
    if (sizeBytes > BackupFile.maxBackupTextLength) return unknown;
    try {
      final text = utf8.decode(await file.readAsBytes());
      if (BackupEncryption.isEncrypted(text)) {
        return (recordCount: null, isPasswordProtected: true);
      }
      return (
        recordCount: BackupFile.tryRecordCount(text),
        isPasswordProtected: false,
      );
    } on FileSystemException {
      return unknown;
    } on FormatException {
      return unknown;
    }
  }

  /// Deletes one backup file from the backup folder, permanently.
  ///
  /// Only a real backup file sitting directly in the backup folder
  /// can be deleted this way: anything else (a path outside the
  /// folder, a subfolder file, a non-backup name, a link pointing
  /// elsewhere) is refused and nothing is touched. The caller is
  /// responsible for asking the person first.
  Future<void> deleteBackup(File file) async {
    final folder = await backupFolder();
    final target = await _checkedBackupFile(folder, file);
    try {
      await target.delete();
    } on FileSystemException {
      throw const BackupException(
        'That backup file could not be deleted. It is still in the '
        'backup folder.',
      );
    }
  }

  /// Deletes every backup except the [keepLatest] newest (by
  /// modified time). Returns the files that were deleted, so the
  /// screen can clear any state pointing at one of them.
  ///
  /// Stops at the first file that cannot be deleted and says how
  /// many were already removed, instead of pretending all went.
  Future<List<File>> deleteOldBackups({int keepLatest = 3}) async {
    final backups = await listBackups();
    if (backups.length <= keepLatest) return const [];
    final deleted = <File>[];
    for (final info in backups.skip(keepLatest)) {
      try {
        await deleteBackup(info.file);
      } on BackupException {
        throw BackupException(
          'Deleted ${deleted.length} old backup(s), then one could '
          'not be deleted. The rest are still in the backup folder.',
        );
      }
      deleted.add(info.file);
    }
    return deleted;
  }

  /// The safety check behind [deleteBackup]: resolves links and
  /// `..` segments, then requires the result to be a backup-named
  /// file directly inside [folder].
  Future<File> _checkedBackupFile(Directory folder, File file) async {
    const refused = BackupException(
      'That file is not a backup in the backup folder, so it was '
      'not deleted.',
    );
    if (!BackupFile.isBackupFileName(p.basename(file.path))) {
      throw refused;
    }
    final String folderPath;
    final String filePath;
    try {
      folderPath = await folder.resolveSymbolicLinks();
      filePath = await file.resolveSymbolicLinks();
    } on FileSystemException {
      throw const BackupException(
        'That backup file could not be found. It may already be '
        'deleted.',
      );
    }
    if (p.dirname(filePath) != folderPath ||
        !BackupFile.isBackupFileName(p.basename(filePath))) {
      throw refused;
    }
    return File(filePath);
  }

  /// Replaces ALL current user data with the contents of [file].
  ///
  /// The whole restore is one database transaction: either every table is
  /// replaced and every link between rows checks out, or nothing changes
  /// at all. The file is fully checked (see [BackupFile.decode]) before
  /// the transaction starts.
  ///
  /// Returns the checked backup, so the screen can say what was restored.
  /// Reads and fully checks a backup file WITHOUT restoring it, so the
  /// screen can show what is inside (export date, record count) before
  /// the person confirms replacing their data.
  Future<BackupData> previewBackup(File file, {String? password}) async {
    final int size;
    try {
      size = await file.length();
    } on FileSystemException {
      throw const BackupException(
        'That backup file could not be read. Nothing was restored.',
      );
    }
    if (size > BackupFile.maxBackupTextLength) {
      throw const BackupException(
        'This backup file is too large to be a My Life OS backup. '
        'Nothing was restored.',
      );
    }
    final String text;
    try {
      // Decode explicitly: readAsString reports invalid UTF-8 as a
      // FileSystemException, which would hide the real problem.
      text = utf8.decode(await file.readAsBytes());
    } on FileSystemException {
      throw const BackupException(
        'That backup file could not be read. Nothing was restored.',
      );
    } on FormatException {
      // Not even text (a photo, a zip, ... renamed to .json).
      throw const BackupException(
        'This file is not a My Life OS backup. Nothing was restored.',
      );
    }
    var plainText = text;
    if (BackupEncryption.isEncrypted(text)) {
      if (password == null || password.isEmpty) {
        // Not an error to show: the screen asks for the password
        // and calls again with it.
        throw const BackupPasswordRequiredException();
      }
      plainText = await BackupEncryption.decrypt(text, password);
    }
    return BackupFile.decode(
      plainText,
      appSchemaVersion: Migrations.latestVersion,
    );
  }

  Future<BackupData> restoreBackup(File file, {String? password}) async {
    final backup = await previewBackup(file, password: password);

    // Safety snapshot: export the current data first, so even a wrong
    // restore can be undone by restoring this snapshot. If the
    // snapshot cannot be written, do not touch the data at all.
    // The snapshot is plain (no password): it stays in the app's own
    // backup folder and must be restorable without asking again.
    await exportBackup();

    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      // Links between tables are checked when the transaction commits
      // instead of after every single row, so tables can be emptied and
      // refilled in any order. If any link is broken, the commit fails
      // and the old data stays exactly as it was.
      await txn.execute('PRAGMA defer_foreign_keys = ON');

      // Empty children before parents, then refill parents before
      // children. A table missing from the backup (made before that
      // table existed) is emptied and left empty.
      for (final table in BackupFile.tablesInRestoreOrder.reversed) {
        await txn.delete(table);
      }
      for (final table in BackupFile.tablesInRestoreOrder) {
        final rows = backup.tables[table] ?? const [];
        if (rows.isEmpty) continue;
        final batch = txn.batch();
        for (final row in rows) {
          // Ids are restored exactly as they were, so links between
          // rows keep pointing at the right places.
          batch.insert(table, row);
        }
        await batch.commit(noResult: true);
      }

      // Do not trust the file: prove every link is sound before the
      // transaction is allowed to commit.
      final violations = await txn.rawQuery('PRAGMA foreign_key_check');
      if (violations.isNotEmpty) {
        throw const BackupException(
          'This backup is damaged (some records point at data that is '
          'not in the backup). Nothing was restored.',
        );
      }

      // Foreign keys only prove the linked expense EXISTS. It must
      // also be the right expense: same account, type expense, and
      // amount = sent + fee, or balances and remittance totals would
      // disagree and later deletes would fail.
      final mismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c
        FROM remittances r
        JOIN transactions t ON t.id = r.transaction_id
        WHERE t.account_id <> r.account_id
           OR t.type <> 'expense'
           OR t.amount_minor <> r.amount_sent_minor + r.fee_minor
      ''');
      if ((Sqflite.firstIntValue(mismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a remittance does not match its '
          'expense record). Nothing was restored.',
        );
      }

      // Same idea for work: a receipt's income must be the right
      // income (same account, type income, same amount), and every
      // entry's received total must equal the sum of its receipts
      // and never exceed a known promised amount.
      final workMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c
        FROM work_receipts r
        JOIN transactions t ON t.id = r.transaction_id
        WHERE t.account_id <> r.account_id
           OR t.type <> 'income'
           OR t.amount_minor <> r.amount_minor
      ''');
      final totalsMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c
        FROM work_entries e
        WHERE e.received_minor <> COALESCE(
                (SELECT SUM(amount_minor) FROM work_receipts
                  WHERE work_entry_id = e.id), 0)
           OR (e.promised_minor IS NOT NULL
               AND e.received_minor > e.promised_minor)
      ''');
      if ((Sqflite.firstIntValue(workMismatched) ?? 0) > 0 ||
          (Sqflite.firstIntValue(totalsMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a work payment does not match its '
          'income record). Nothing was restored.',
        );
      }

      // Same idea for recurring: a rule's category must match its
      // kind, and a confirmed month's transaction must be the right
      // kind of money movement (income for a salary rule, expense for
      // rent). The account and category of that transaction may
      // legitimately differ from the rule's current defaults (the
      // account is chosen when confirming; the rule may be edited
      // later), so only the type is cross-checked. Confirmed <=>
      // linked, one month per period and one transaction per month
      // are already enforced by the table CHECKs/UNIQUEs on insert.
      final recurringMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c FROM (
          SELECT r.id
          FROM recurring_rules r
          JOIN categories c ON c.id = r.category_id
          WHERE c.kind <> r.kind
          UNION ALL
          SELECT o.id
          FROM recurring_occurrences o
          JOIN recurring_rules r ON r.id = o.rule_id
          JOIN transactions t ON t.id = o.transaction_id
          WHERE t.type <> r.kind
        )
      ''');
      if ((Sqflite.firstIntValue(recurringMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a recurring month does not match '
          'its transaction record). Nothing was restored.',
        );
      }

      // Same idea for Dena-Paona: a loan's transaction must be the
      // right movement (gave -> loan_out, took -> loan_in, same
      // account and amount, account currency = loan currency), a
      // payment's transaction must move the money back the other
      // way through a same-currency account, no payment may predate
      // its loan, and payments may never add up past the principal.
      // Otherwise balances and remaining amounts would disagree.
      final loanMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c FROM (
          SELECT l.id
          FROM loans l
          JOIN transactions t ON t.id = l.transaction_id
          JOIN accounts a ON a.id = l.account_id
          WHERE t.account_id <> l.account_id
             OR t.amount_minor <> l.amount_minor
             OR t.occurred_on <> l.occurred_on
             OR a.currency_code <> l.currency_code
             OR t.type <> CASE l.kind
                            WHEN 'gave' THEN 'loan_out'
                            ELSE 'loan_in' END
          UNION ALL
          SELECT p.id
          FROM loan_payments p
          JOIN loans l ON l.id = p.loan_id
          JOIN transactions t ON t.id = p.transaction_id
          JOIN accounts a ON a.id = p.account_id
          WHERE t.account_id <> p.account_id
             OR t.amount_minor <> p.amount_minor
             OR t.occurred_on <> p.paid_on
             OR a.currency_code <> l.currency_code
             OR p.paid_on < l.occurred_on
             OR t.type <> CASE l.kind
                            WHEN 'gave' THEN 'loan_in'
                            ELSE 'loan_out' END
          UNION ALL
          SELECT l.id
          FROM loans l
          WHERE COALESCE((SELECT SUM(amount_minor) FROM loan_payments
                           WHERE loan_id = l.id), 0) > l.amount_minor
        )
      ''');
      if ((Sqflite.firstIntValue(loanMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a Dena-Paona loan does not match '
          'its transaction record). Nothing was restored.',
        );
      }

      // Same idea for Cash milano: an adjusted reconciliation's
      // transaction must be the right correction (adjustment_in
      // when counted was more, adjustment_out when less, same
      // account, amount = the difference, same date). And every
      // adjustment transaction must belong to a reconciliation:
      // an orphan adjustment would change a balance with no count
      // or reason behind it.
      final cashMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c FROM (
          SELECT r.id
          FROM cash_reconciliations r
          JOIN transactions t ON t.id = r.transaction_id
          WHERE t.account_id <> r.account_id
             OR t.amount_minor <> ABS(r.difference_minor)
             OR t.occurred_on <> r.reconciled_on
             OR t.type <> CASE WHEN r.difference_minor > 0
                               THEN 'adjustment_in'
                               ELSE 'adjustment_out' END
          UNION ALL
          SELECT t.id
          FROM transactions t
          WHERE t.type IN ('adjustment_in', 'adjustment_out')
            AND NOT EXISTS (
              SELECT 1 FROM cash_reconciliations r
              WHERE r.transaction_id = t.id)
        )
      ''');
      if ((Sqflite.firstIntValue(cashMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a Cash milano adjustment does '
          'not match its count record). Nothing was restored.',
        );
      }

      // Same idea for bills: a bill's category must be an expense
      // category, a payment's transaction must be that bill's
      // expense (same category, amount and account), and the
      // period key must fit the bill's frequency and due date
      // (monthly 'YYYY-MM', yearly 'YYYY', weekly the due date),
      // or a period could be paid twice after a restore.
      final billMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c FROM (
          SELECT b.id
          FROM bills b
          JOIN categories c ON c.id = b.category_id
          WHERE c.kind <> 'expense'
          UNION ALL
          SELECT p.id
          FROM bill_payments p
          JOIN bills b ON b.id = p.bill_id
          JOIN transactions t ON t.id = p.transaction_id
          WHERE t.type <> 'expense'
             OR t.category_id <> b.category_id
             OR t.amount_minor <> p.amount_minor
             OR t.account_id <> p.account_id
             OR p.period_key <> CASE b.frequency
                                   WHEN 'monthly'
                                     THEN substr(p.due_on, 1, 7)
                                   WHEN 'yearly'
                                     THEN substr(p.due_on, 1, 4)
                                   ELSE p.due_on END
        )
      ''');
      if ((Sqflite.firstIntValue(billMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a bill payment does not match '
          'its expense record). Nothing was restored.',
        );
      }

      // Same idea for salary slips: a linked income must be the
      // salary that arrived (type income, amount = actual
      // received, same account, same date).
      final salaryMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c
        FROM salary_slips s
        JOIN transactions t ON t.id = s.transaction_id
        WHERE t.type <> 'income'
           OR t.amount_minor <> s.actual_received_minor
           OR t.account_id <> s.account_id
           OR t.occurred_on <> s.received_on
      ''');
      if ((Sqflite.firstIntValue(salaryMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a salary slip does not match '
          'its income record). Nothing was restored.',
        );
      }

      // Same idea for barir hishab: a home entry linked to a
      // remittance must be exactly the amount received at home,
      // or the home book and the remittance record would disagree
      // about the same money.
      final homeMismatched = await txn.rawQuery('''
        SELECT COUNT(*) AS c
        FROM home_entries h
        JOIN remittances r ON r.id = h.remittance_id
        WHERE h.amount_minor <> r.amount_received_minor
      ''');
      if ((Sqflite.firstIntValue(homeMismatched) ?? 0) > 0) {
        throw const BackupException(
          'This backup is damaged (a barir hishab entry does not '
          'match its remittance). Nothing was restored.',
        );
      }
    });

    return backup;
  }
}
