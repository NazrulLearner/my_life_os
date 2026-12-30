import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../finance/domain/category_name.dart';
import '../../settings/domain/savings_reminder_settings.dart';
import '../domain/work_entry.dart';
import '../domain/work_job.dart';

/// A work change that is not allowed. [message] is safe to show.
class InvalidWorkException implements Exception {
  const InvalidWorkException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes work entries and receipts.
///
/// Accounting: a receipt with an account owns ONE income transaction
/// (category "Work income", into that account, dated the received
/// date). Add, edit and delete of a receipt always change both rows
/// in ONE database transaction, and the entry's received total is
/// recalculated from its receipts in the same transaction, so the
/// work record, the account balance and the owed amount can never
/// disagree. A receipt without an account is just a payment record
/// (for example cash that is not tracked in an account).
class WorkRepository {
  WorkRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// The income category every work receipt transaction belongs to.
  /// Created on first use; unarchived if it was archived.
  static const String categoryName = 'Work income';

  /// All entries, newest work date first, with receipt counts.
  Future<List<WorkEntry>> getEntries() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT e.*, COUNT(r.id) AS receipt_count
FROM work_entries e
LEFT JOIN work_receipts r ON r.work_entry_id = e.id
GROUP BY e.id
ORDER BY e.work_date DESC, e.id DESC
''');
    return rows.map(_entryFromRow).toList();
  }

  /// Receipts of one entry, newest received first.
  Future<List<WorkReceipt>> getReceipts(int entryId) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
SELECT r.*, a.name AS account_name
FROM work_receipts r
LEFT JOIN accounts a ON a.id = r.account_id
WHERE r.work_entry_id = ?
ORDER BY r.received_on DESC, r.id DESC
''',
      [entryId],
    );
    return rows.map(_receiptFromRow).toList();
  }

  /// People extra work was done for before, most recent first.
  Future<List<String>> getPastPeople() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT person_name, MAX(work_date) AS last_work
FROM work_entries
WHERE person_name IS NOT NULL AND length(trim(person_name)) > 0
GROUP BY person_name COLLATE NOCASE
ORDER BY last_work DESC, person_name
''');
    return rows.map((row) => row['person_name'] as String).toList();
  }

  WorkEntry _entryFromRow(Map<String, Object?> row) {
    return WorkEntry(
      id: row['id'] as int,
      kind: WorkKind.fromCode(row['kind'] as String),
      workDate: row['work_date'] as String,
      basicMinutes: row['basic_minutes'] as int,
      overtimeMinutes: row['overtime_minutes'] as int,
      title: row['title'] as String?,
      personName: row['person_name'] as String?,
      promisedMinor: row['promised_minor'] as int?,
      receivedMinor: row['received_minor'] as int,
      note: row['note'] as String?,
      receiptCount: (row['receipt_count'] as num?)?.toInt() ?? 0,
      jobId: row['job_id'] as int?,
    );
  }

  WorkReceipt _receiptFromRow(Map<String, Object?> row) {
    return WorkReceipt(
      id: row['id'] as int,
      workEntryId: row['work_entry_id'] as int,
      amountMinor: row['amount_minor'] as int,
      receivedOn: row['received_on'] as String,
      accountId: row['account_id'] as int?,
      accountName: row['account_name'] as String?,
      transactionId: row['transaction_id'] as int?,
      note: row['note'] as String?,
    );
  }

  /// Employee name printed on duty slips (app_settings, so it is
  /// included in backups). Defaults to 'Nazrul'.
  Future<String> getSlipEmployeeName() async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'app_settings',
      where: 'key = ?',
      whereArgs: [SettingKeys.dutySlipEmployeeName],
      limit: 1,
    );
    if (rows.isEmpty) return 'Nazrul';
    final value = (rows.first['value'] as String?)?.trim() ?? '';
    return value.isEmpty ? 'Nazrul' : value;
  }

  Future<void> setSlipEmployeeName(String name) async {
    final db = await _appDatabase.database;
    await db.insert('app_settings', {
      'key': SettingKeys.dutySlipEmployeeName,
      'value': name.trim(),
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // -------------------------------------------------------------------
  // Job / company profiles (schema v9): entered once when work starts.
  // -------------------------------------------------------------------

  /// All jobs, active first, newest start first.
  Future<List<WorkJob>> getJobs() async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'work_jobs',
      orderBy: 'is_active DESC, start_date DESC, id DESC',
    );
    return rows.map(_jobFromRow).toList();
  }

  WorkJob _jobFromRow(Map<String, Object?> row) => WorkJob(
    id: row['id'] as int,
    company: row['company'] as String,
    site: row['site'] as String?,
    contactName: row['contact_name'] as String?,
    contactPhone: row['contact_phone'] as String?,
    payType: WorkPayType.fromCode(row['pay_type'] as String),
    rateMinor: row['rate_minor'] as int?,
    overtimeRateMinor: row['overtime_rate_minor'] as int?,
    paySchedule: WorkPaySchedule.fromCode(row['pay_schedule'] as String),
    payDay: row['pay_day'] as int?,
    startDate: row['start_date'] as String,
    endDate: row['end_date'] as String?,
    isActive: row['is_active'] == 1,
    note: row['note'] as String?,
  );

  Map<String, Object?> _jobValues({
    required String company,
    String? site,
    String? contactName,
    String? contactPhone,
    required WorkPayType payType,
    int? rateMinor,
    int? overtimeRateMinor,
    required WorkPaySchedule paySchedule,
    int? payDay,
    required String startDate,
    String? endDate,
    String? note,
  }) {
    if (company.trim().isEmpty) {
      throw const InvalidWorkException('Enter the company / job name.');
    }
    if (!AppDates.isValidDbDate(startDate)) {
      throw const InvalidWorkException('The start date is not a real date.');
    }
    if (endDate != null &&
        (!AppDates.isValidDbDate(endDate) ||
            endDate.compareTo(startDate) < 0)) {
      throw const InvalidWorkException(
        'The end date cannot be before the start date.',
      );
    }
    if ((rateMinor != null && rateMinor <= 0) ||
        (overtimeRateMinor != null && overtimeRateMinor <= 0)) {
      throw const InvalidWorkException('Rates must be greater than zero.');
    }
    final phone = _cleanText(contactPhone);
    if (phone != null && !WorkJobMath.isValidPhone(phone)) {
      throw const InvalidWorkException(
        'That phone number does not look right. '
        'Use the full number, for example +974 5555 1234.',
      );
    }
    // pay_day only means something for weekly / monthly schedules.
    final cleanPayDay = switch (paySchedule) {
      WorkPaySchedule.weekly =>
        (payDay == null || (payDay >= 1 && payDay <= 7)) ? payDay : null,
      WorkPaySchedule.monthlyDate =>
        (payDay == null || (payDay >= 1 && payDay <= 31)) ? payDay : null,
      _ => null,
    };
    if (payDay != null &&
        cleanPayDay == null &&
        (paySchedule == WorkPaySchedule.weekly ||
            paySchedule == WorkPaySchedule.monthlyDate)) {
      throw const InvalidWorkException('That pay day is not valid.');
    }
    return {
      'company': company.trim(),
      'site': _cleanText(site),
      'contact_name': _cleanText(contactName),
      'contact_phone': phone,
      'pay_type': payType.code,
      'rate_minor': rateMinor,
      'overtime_rate_minor': overtimeRateMinor,
      'pay_schedule': paySchedule.code,
      'pay_day': cleanPayDay,
      'start_date': startDate,
      'end_date': endDate,
      'note': _cleanText(note),
    };
  }

  Future<int> addJob({
    required String company,
    String? site,
    String? contactName,
    String? contactPhone,
    WorkPayType payType = WorkPayType.hourly,
    int? rateMinor,
    int? overtimeRateMinor,
    WorkPaySchedule paySchedule = WorkPaySchedule.daily,
    int? payDay,
    required String startDate,
    String? endDate,
    String? note,
  }) async {
    final values = _jobValues(
      company: company,
      site: site,
      contactName: contactName,
      contactPhone: contactPhone,
      payType: payType,
      rateMinor: rateMinor,
      overtimeRateMinor: overtimeRateMinor,
      paySchedule: paySchedule,
      payDay: payDay,
      startDate: startDate,
      endDate: endDate,
      note: note,
    );
    final db = await _appDatabase.database;
    return db.insert('work_jobs', values);
  }

  Future<void> updateJob({
    required int id,
    required String company,
    String? site,
    String? contactName,
    String? contactPhone,
    WorkPayType payType = WorkPayType.hourly,
    int? rateMinor,
    int? overtimeRateMinor,
    WorkPaySchedule paySchedule = WorkPaySchedule.daily,
    int? payDay,
    required String startDate,
    String? endDate,
    String? note,
  }) async {
    final values = _jobValues(
      company: company,
      site: site,
      contactName: contactName,
      contactPhone: contactPhone,
      payType: payType,
      rateMinor: rateMinor,
      overtimeRateMinor: overtimeRateMinor,
      paySchedule: paySchedule,
      payDay: payDay,
      startDate: startDate,
      endDate: endDate,
      note: note,
    );
    final db = await _appDatabase.database;
    final count = await db.update(
      'work_jobs',
      {...values, 'updated_at': DateTime.now().toUtc().toIso8601String()},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidWorkException(
        'This job no longer exists. Refresh the list and try again.',
      );
    }
  }

  /// Archive (finished) or unarchive a job. Entries stay linked.
  Future<void> setJobActive(int id, {required bool isActive}) async {
    final db = await _appDatabase.database;
    final count = await db.update(
      'work_jobs',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidWorkException(
        'This job no longer exists. Refresh the list and try again.',
      );
    }
  }

  /// How many entries link to a job.
  Future<int> jobEntryCount(int jobId) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM work_entries WHERE job_id = ?',
      [jobId],
    );
    return (rows.first['c'] as num).toInt();
  }

  /// Deletes a job ONLY when no entries or salary slips link to
  /// it. With history the record must stay, so archive is the way
  /// (explained in message).
  Future<void> deleteJob(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final linked = await txn.rawQuery(
        'SELECT (SELECT COUNT(*) FROM work_entries WHERE job_id = ?) '
        '+ (SELECT COUNT(*) FROM salary_slips WHERE job_id = ?) AS c',
        [id, id],
      );
      final count = (linked.first['c'] as num).toInt();
      if (count > 0) {
        throw InvalidWorkException(
          '$count ${count == 1 ? 'record is' : 'records are'} linked to '
          'this job, so it cannot be deleted. Archive it instead — '
          'the history stays and it leaves the active list.',
        );
      }
      final deleted = await txn.delete(
        'work_jobs',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (deleted == 0) {
        throw const InvalidWorkException(
          'This job no longer exists. Refresh the list and try again.',
        );
      }
    });
  }

  Future<void> _validateJob(Transaction txn, int? jobId) async {
    if (jobId == null) return;
    final rows = await txn.query(
      'work_jobs',
      columns: ['id'],
      where: 'id = ?',
      whereArgs: [jobId],
    );
    if (rows.isEmpty) {
      throw const InvalidWorkException(
        'The chosen job no longer exists. Please choose another one.',
      );
    }
  }

  /// One-tap duty for [date] ('YYYY-MM-DD', usually today): creates
  /// the duty entry (basic 10 hours) or updates its overtime. Any
  /// promised amount, note or receipts already on the day are kept.
  Future<void> setDutyDay(String date, {required int overtimeMinutes}) async {
    if (!AppDates.isValidDbDate(date)) {
      throw const InvalidWorkException('The date is not a real date.');
    }
    _validateMinutes(WorkMath.basicDutyMinutes, overtimeMinutes);
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'work_entries',
        where: "kind = 'duty' AND work_date = ?",
        whereArgs: [date],
      );
      if (existing.isEmpty) {
        // Link the most recent active job and prefill the promised
        // amount from its rate, so the daily tap stays one tap.
        final jobs = await txn.query(
          'work_jobs',
          where: 'is_active = 1',
          orderBy: 'start_date DESC, id DESC',
          limit: 1,
        );
        final job = jobs.isEmpty ? null : _jobFromRow(jobs.first);
        await txn.insert('work_entries', {
          'kind': 'duty',
          'work_date': date,
          'basic_minutes': WorkMath.basicDutyMinutes,
          'overtime_minutes': overtimeMinutes,
          'job_id': job?.id,
          'promised_minor': job == null
              ? null
              : WorkJobMath.suggestedPromisedMinor(
                  job,
                  basicMinutes: WorkMath.basicDutyMinutes,
                  overtimeMinutes: overtimeMinutes,
                ),
        });
      } else {
        final row = existing.first;
        final values = <String, Object?>{
          'overtime_minutes': overtimeMinutes,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        // Keep an auto promised amount in step with overtime, but
        // never overwrite one that was edited by hand: only when the
        // stored amount still equals the old auto suggestion.
        final jobId = row['job_id'] as int?;
        if (jobId != null) {
          final jobs = await txn.query(
            'work_jobs',
            where: 'id = ?',
            whereArgs: [jobId],
          );
          if (jobs.isNotEmpty) {
            final job = _jobFromRow(jobs.first);
            final basic = row['basic_minutes'] as int;
            final oldSuggested = WorkJobMath.suggestedPromisedMinor(
              job,
              basicMinutes: basic,
              overtimeMinutes: row['overtime_minutes'] as int,
            );
            if (oldSuggested != null && row['promised_minor'] == oldSuggested) {
              values['promised_minor'] = WorkJobMath.suggestedPromisedMinor(
                job,
                basicMinutes: basic,
                overtimeMinutes: overtimeMinutes,
              );
            }
          }
        }
        await txn.update(
          'work_entries',
          values,
          where: 'id = ?',
          whereArgs: [row['id']],
        );
      }
    });
  }

  /// Removes the duty entry of [date] (undo of the one-tap button).
  /// Refused when payments were already received for that day, so
  /// money records are never deleted by an undo tap.
  Future<void> removeDutyDay(String date) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'work_entries',
        columns: ['id', 'received_minor'],
        where: "kind = 'duty' AND work_date = ?",
        whereArgs: [date],
      );
      if (rows.isEmpty) return;
      if ((rows.first['received_minor'] as int) > 0) {
        throw const InvalidWorkException(
          'Payments were already received for this duty day. '
          'Open the entry and delete it from there if you really mean it.',
        );
      }
      await txn.delete(
        'work_entries',
        where: 'id = ?',
        whereArgs: [rows.first['id']],
      );
    });
  }

  /// Adds an entry. When [receivedNowMinor] is above zero, the first
  /// receipt is recorded in the same transaction (into
  /// [receivedAccountId] when chosen). Returns the new entry id.
  Future<int> addEntry({
    required WorkKind kind,
    required String workDate,
    required int basicMinutes,
    required int overtimeMinutes,
    String? title,
    String? personName,
    int? promisedMinor,
    String? note,
    int? jobId,
    int receivedNowMinor = 0,
    String? receivedOn,
    int? receivedAccountId,
  }) async {
    final clean = _validateEntry(
      kind: kind,
      workDate: workDate,
      basicMinutes: basicMinutes,
      overtimeMinutes: overtimeMinutes,
      title: title,
      personName: personName,
      promisedMinor: promisedMinor,
    );
    if (receivedNowMinor < 0) {
      throw const InvalidWorkException(
        'The amount received cannot be negative.',
      );
    }
    if (!WorkMath.canReceive(
      promisedMinor: promisedMinor,
      alreadyReceivedMinor: 0,
      amountMinor: receivedNowMinor == 0 ? 1 : receivedNowMinor,
    )) {
      throw const InvalidWorkException(
        'Received cannot be more than the promised amount.',
      );
    }
    final db = await _appDatabase.database;
    try {
      return await db.transaction((txn) async {
        await _validateJob(txn, jobId);
        if (kind == WorkKind.duty) {
          await _ensureNoOtherDuty(txn, workDate, null);
        }
        final id = await txn.insert('work_entries', {
          'kind': kind.code,
          'work_date': workDate,
          'basic_minutes': basicMinutes,
          'overtime_minutes': overtimeMinutes,
          'title': clean.title,
          'person_name': clean.person,
          'promised_minor': promisedMinor,
          'job_id': jobId,
          'received_minor': 0,
          'note': _cleanText(note),
        });
        if (receivedNowMinor > 0) {
          await _insertReceipt(
            txn,
            entryId: id,
            amountMinor: receivedNowMinor,
            receivedOn: receivedOn ?? workDate,
            accountId: receivedAccountId,
            note: null,
          );
          await _recalculateReceived(txn, id);
        }
        return id;
      });
    } on DatabaseException catch (error) {
      throw _translate(error, kind, workDate);
    }
  }

  /// Edits an entry. The kind cannot change (a duty day stays a duty
  /// day); receipts are edited separately. The promised amount cannot
  /// be lowered below what was already received.
  Future<void> updateEntry({
    required int id,
    required String workDate,
    required int basicMinutes,
    required int overtimeMinutes,
    String? title,
    String? personName,
    int? promisedMinor,
    String? note,
    int? jobId,
  }) async {
    final db = await _appDatabase.database;
    try {
      await db.transaction((txn) async {
        await _validateJob(txn, jobId);
        final current = await txn.query(
          'work_entries',
          columns: ['kind', 'received_minor'],
          where: 'id = ?',
          whereArgs: [id],
        );
        if (current.isEmpty) {
          throw const InvalidWorkException(
            'This work entry no longer exists. Refresh the list and try again.',
          );
        }
        final kind = WorkKind.fromCode(current.first['kind'] as String);
        final clean = _validateEntry(
          kind: kind,
          workDate: workDate,
          basicMinutes: basicMinutes,
          overtimeMinutes: overtimeMinutes,
          title: title,
          personName: personName,
          promisedMinor: promisedMinor,
        );
        final received = current.first['received_minor'] as int;
        if (promisedMinor != null && promisedMinor < received) {
          throw const InvalidWorkException(
            'The promised amount cannot be less than what was already '
            'received. Edit the receipts first.',
          );
        }
        if (kind == WorkKind.duty) {
          await _ensureNoOtherDuty(txn, workDate, id);
        }
        await txn.update(
          'work_entries',
          {
            'work_date': workDate,
            'basic_minutes': basicMinutes,
            'overtime_minutes': overtimeMinutes,
            'title': clean.title,
            'person_name': clean.person,
            'promised_minor': promisedMinor,
            'job_id': jobId,
            'note': _cleanText(note),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
      });
    } on DatabaseException catch (error) {
      throw _translate(error, null, workDate);
    }
  }

  /// Deletes an entry AND its receipts and their income transactions,
  /// in one transaction, so balances go back to before the payments.
  Future<void> deleteEntry(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'work_entries',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidWorkException(
          'This work entry no longer exists. Refresh the list and try again.',
        );
      }
      final receipts = await txn.query(
        'work_receipts',
        columns: ['transaction_id'],
        where: 'work_entry_id = ?',
        whereArgs: [id],
      );
      await txn.delete(
        'work_receipts',
        where: 'work_entry_id = ?',
        whereArgs: [id],
      );
      for (final receipt in receipts) {
        final transactionId = receipt['transaction_id'] as int?;
        if (transactionId != null) {
          await txn.delete(
            'transactions',
            where: 'id = ?',
            whereArgs: [transactionId],
          );
        }
      }
      await txn.delete('work_entries', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Records a payment received for an entry. With [accountId] the
  /// money is also posted as income into that account, exactly once.
  Future<void> addReceipt({
    required int entryId,
    required int amountMinor,
    required String receivedOn,
    int? accountId,
    String? note,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final entry = await _entryRow(txn, entryId);
      _validateReceiptAmount(
        promisedMinor: entry['promised_minor'] as int?,
        alreadyReceivedMinor: entry['received_minor'] as int,
        amountMinor: amountMinor,
        receivedOn: receivedOn,
      );
      await _insertReceipt(
        txn,
        entryId: entryId,
        amountMinor: amountMinor,
        receivedOn: receivedOn,
        accountId: accountId,
        note: note,
      );
      await _recalculateReceived(txn, entryId);
    });
  }

  /// Edits a receipt and its income transaction together. Removing
  /// the account deletes the income transaction; choosing an account
  /// where there was none creates it.
  Future<void> updateReceipt({
    required int receiptId,
    required int amountMinor,
    required String receivedOn,
    int? accountId,
    String? note,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'work_receipts',
        where: 'id = ?',
        whereArgs: [receiptId],
      );
      if (rows.isEmpty) {
        throw const InvalidWorkException(
          'This payment no longer exists. Refresh and try again.',
        );
      }
      final current = rows.first;
      final entryId = current['work_entry_id'] as int;
      final entry = await _entryRow(txn, entryId);
      final othersReceived =
          (entry['received_minor'] as int) - (current['amount_minor'] as int);
      _validateReceiptAmount(
        promisedMinor: entry['promised_minor'] as int?,
        alreadyReceivedMinor: othersReceived,
        amountMinor: amountMinor,
        receivedOn: receivedOn,
      );
      final oldTransactionId = current['transaction_id'] as int?;
      int? transactionId;
      if (accountId != null) {
        await _validateAccount(
          txn,
          accountId,
          keepAccountId: current['account_id'] as int?,
        );
        transactionId = await _writeIncomeTransaction(
          txn,
          existingTransactionId: oldTransactionId,
          entry: entry,
          amountMinor: amountMinor,
          accountId: accountId,
          receivedOn: receivedOn,
          note: note,
        );
      } else if (oldTransactionId != null) {
        // Receipt first below would break the link, so clear the link
        // by updating the receipt, then delete the transaction.
        transactionId = null;
      }
      await txn.update(
        'work_receipts',
        {
          'amount_minor': amountMinor,
          'received_on': receivedOn,
          'account_id': accountId,
          'transaction_id': transactionId,
          'note': _cleanText(note),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [receiptId],
      );
      if (accountId == null && oldTransactionId != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [oldTransactionId],
        );
      }
      await _recalculateReceived(txn, entryId);
    });
  }

  /// Deletes a receipt and its income transaction; the entry's
  /// received total and owed amount follow in the same transaction.
  Future<void> deleteReceipt(int receiptId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'work_receipts',
        columns: ['work_entry_id', 'transaction_id'],
        where: 'id = ?',
        whereArgs: [receiptId],
      );
      if (rows.isEmpty) {
        throw const InvalidWorkException(
          'This payment no longer exists. Refresh and try again.',
        );
      }
      await txn.delete(
        'work_receipts',
        where: 'id = ?',
        whereArgs: [receiptId],
      );
      final transactionId = rows.first['transaction_id'] as int?;
      if (transactionId != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [transactionId],
        );
      }
      await _recalculateReceived(txn, rows.first['work_entry_id'] as int);
    });
  }

  // -------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------

  Future<Map<String, Object?>> _entryRow(Transaction txn, int entryId) async {
    final rows = await txn.query(
      'work_entries',
      where: 'id = ?',
      whereArgs: [entryId],
    );
    if (rows.isEmpty) {
      throw const InvalidWorkException(
        'This work entry no longer exists. Refresh the list and try again.',
      );
    }
    return rows.first;
  }

  Future<void> _insertReceipt(
    Transaction txn, {
    required int entryId,
    required int amountMinor,
    required String receivedOn,
    required int? accountId,
    required String? note,
  }) async {
    int? transactionId;
    if (accountId != null) {
      await _validateAccount(txn, accountId);
      final entry = await _entryRow(txn, entryId);
      transactionId = await _writeIncomeTransaction(
        txn,
        entry: entry,
        amountMinor: amountMinor,
        accountId: accountId,
        receivedOn: receivedOn,
        note: note,
      );
    }
    await txn.insert('work_receipts', {
      'work_entry_id': entryId,
      'amount_minor': amountMinor,
      'received_on': receivedOn,
      'account_id': accountId,
      'transaction_id': transactionId,
      'note': _cleanText(note),
    });
  }

  /// received_minor always equals the sum of the receipts.
  Future<void> _recalculateReceived(Transaction txn, int entryId) async {
    await txn.rawUpdate(
      '''
UPDATE work_entries
SET received_minor = COALESCE(
      (SELECT SUM(amount_minor) FROM work_receipts
        WHERE work_entry_id = ?), 0),
    updated_at = ?
WHERE id = ?
''',
      [entryId, DateTime.now().toUtc().toIso8601String(), entryId],
    );
  }

  Future<int> _writeIncomeTransaction(
    Transaction txn, {
    int? existingTransactionId,
    required Map<String, Object?> entry,
    required int amountMinor,
    required int accountId,
    required String receivedOn,
    String? note,
  }) async {
    final categoryId = await _ensureWorkIncomeCategory(txn);
    final kind = WorkKind.fromCode(entry['kind'] as String);
    final person = (entry['person_name'] as String?)?.trim() ?? '';
    final title = (entry['title'] as String?)?.trim() ?? '';
    final base = kind == WorkKind.duty
        ? 'Duty payment'
        : 'Work payment${person.isEmpty ? '' : ' from $person'}'
              '${title.isEmpty ? '' : ' ($title)'}';
    final cleanNote = _cleanText(note);
    final values = {
      'type': 'income',
      'amount_minor': amountMinor,
      'account_id': accountId,
      'to_account_id': null,
      'category_id': categoryId,
      'occurred_on': receivedOn,
      'note': cleanNote == null ? base : '$base — $cleanNote',
    };
    if (existingTransactionId != null) {
      final count = await txn.update(
        'transactions',
        {...values, 'updated_at': DateTime.now().toUtc().toIso8601String()},
        where: 'id = ?',
        whereArgs: [existingTransactionId],
      );
      if (count > 0) return existingTransactionId;
    }
    return txn.insert('transactions', values);
  }

  Future<int> _ensureWorkIncomeCategory(Transaction txn) async {
    final rows = await txn.query(
      'categories',
      columns: ['id', 'name', 'is_archived'],
      where: 'kind = ?',
      whereArgs: ['income'],
    );
    for (final row in rows) {
      if (CategoryName.key(row['name'] as String) ==
          CategoryName.key(categoryName)) {
        final id = row['id'] as int;
        if (row['is_archived'] == 1) {
          await txn.update(
            'categories',
            {'is_archived': 0},
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        return id;
      }
    }
    final order = await txn.rawQuery(
      'SELECT COALESCE(MAX(sort_order), 0) + 1 AS next '
      'FROM categories WHERE kind = ?',
      ['income'],
    );
    return txn.insert('categories', {
      'name': categoryName,
      'kind': 'income',
      'sort_order': (order.first['next'] as num).toInt(),
    });
  }

  Future<void> _validateAccount(
    Transaction txn,
    int accountId, {
    int? keepAccountId,
  }) async {
    final rows = await txn.query(
      'accounts',
      columns: ['is_archived'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (rows.isEmpty) {
      throw const InvalidWorkException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (rows.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidWorkException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
  }

  Future<void> _ensureNoOtherDuty(
    Transaction txn,
    String workDate,
    int? exceptId,
  ) async {
    final rows = await txn.query(
      'work_entries',
      columns: ['id'],
      where: "kind = 'duty' AND work_date = ?",
      whereArgs: [workDate],
    );
    if (rows.any((row) => row['id'] != exceptId)) {
      throw const InvalidWorkException(
        'Duty is already recorded for this date. '
        'Edit that day instead of adding it again.',
      );
    }
  }

  void _validateMinutes(int basicMinutes, int overtimeMinutes) {
    if (basicMinutes < 0 || basicMinutes > 1440) {
      throw const InvalidWorkException('Basic hours must be between 0 and 24.');
    }
    if (overtimeMinutes < 0 || overtimeMinutes > 1440) {
      throw const InvalidWorkException(
        'Overtime hours must be between 0 and 24.',
      );
    }
  }

  ({String? title, String? person}) _validateEntry({
    required WorkKind kind,
    required String workDate,
    required int basicMinutes,
    required int overtimeMinutes,
    required String? title,
    required String? personName,
    required int? promisedMinor,
  }) {
    if (!AppDates.isValidDbDate(workDate)) {
      throw const InvalidWorkException('The date is not a real date.');
    }
    _validateMinutes(basicMinutes, overtimeMinutes);
    if (promisedMinor != null && promisedMinor < 0) {
      throw const InvalidWorkException(
        'The promised amount cannot be negative.',
      );
    }
    if (kind == WorkKind.duty) {
      if (basicMinutes <= 0) {
        throw const InvalidWorkException(
          'Basic duty hours must be more than zero.',
        );
      }
      return (title: null, person: _cleanText(personName));
    }
    final cleanTitle = _cleanText(title);
    final cleanPerson = _cleanText(personName);
    if (cleanPerson == null) {
      throw const InvalidWorkException('Enter who the work was for.');
    }
    if (cleanTitle == null) {
      throw const InvalidWorkException('Enter what the work was.');
    }
    return (title: cleanTitle, person: cleanPerson);
  }

  void _validateReceiptAmount({
    required int? promisedMinor,
    required int alreadyReceivedMinor,
    required int amountMinor,
    required String receivedOn,
  }) {
    if (!AppDates.isValidDbDate(receivedOn)) {
      throw const InvalidWorkException('The received date is not a real date.');
    }
    if (amountMinor <= 0) {
      throw const InvalidWorkException(
        'The amount received must be greater than zero.',
      );
    }
    if (!WorkMath.canReceive(
      promisedMinor: promisedMinor,
      alreadyReceivedMinor: alreadyReceivedMinor,
      amountMinor: amountMinor,
    )) {
      throw const InvalidWorkException(
        'That is more than the promised amount still owed. '
        'Edit the promised amount first if it changed.',
      );
    }
  }

  Exception _translate(
    DatabaseException error,
    WorkKind? kind,
    String workDate,
  ) {
    if (error.isUniqueConstraintError()) {
      return const InvalidWorkException(
        'Duty is already recorded for this date. '
        'Edit that day instead of adding it again.',
      );
    }
    return error;
  }

  String? _cleanText(String? text) {
    final clean = text?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
