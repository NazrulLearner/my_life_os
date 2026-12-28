import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../finance/domain/category_name.dart';
import '../domain/salary_slip.dart';

/// A salary-slip change that is not allowed. [message] is safe to show.
class InvalidSalarySlipException implements Exception {
  const InvalidSalarySlipException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes salary slips.
///
/// Accounting (see the domain header for the full design): a slip
/// by itself moves no money. Marking received either links ONE
/// existing unlinked income transaction, records that the money is
/// already counted elsewhere (posts nothing), or — only when the
/// user explicitly chooses "not recorded yet" — creates exactly
/// ONE income transaction. Every change that touches both the slip
/// and its transaction happens in ONE database transaction, so
/// slip, income and account balance can never disagree.
///
/// Deleting a slip or undoing "received" never deletes the linked
/// income (the schema cannot tell slip-created from adopted); it
/// unlinks it, and the income becomes an ordinary Finance entry
/// again. Deductions are deleted with their slip.
class SalarySlipRepository {
  SalarySlipRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// The income category slip-created salary belongs to. Seeded
  /// with the app; recreated/unarchived on first use if needed,
  /// like "Work income" for work receipts.
  static const String categoryName = 'Salary';

  /// Slip amounts are QAR, like all Work money, so the account
  /// must be a QAR account.
  static const String currencyCode = 'QAR';

  /// All slips, newest period first, with deductions.
  Future<List<SalarySlip>> getSlips() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT s.*, j.company AS job_company, a.name AS account_name
FROM salary_slips s
LEFT JOIN work_jobs j ON j.id = s.job_id
LEFT JOIN accounts a ON a.id = s.account_id
ORDER BY s.period DESC, s.id DESC
''');
    if (rows.isEmpty) return const [];
    final deductionRows = await db.query(
      'salary_deductions',
      orderBy: 'slip_id, sort_order, id',
    );
    final bySlip = <int, List<SalaryDeduction>>{};
    for (final row in deductionRows) {
      bySlip
          .putIfAbsent(row['slip_id'] as int, () => [])
          .add(_deductionFromRow(row));
    }
    return [
      for (final row in rows)
        _slipFromRow(row, bySlip[row['id'] as int] ?? const []),
    ];
  }

  /// One slip with deductions, or null when it no longer exists.
  Future<SalarySlip?> getSlip(int id) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
SELECT s.*, j.company AS job_company, a.name AS account_name
FROM salary_slips s
LEFT JOIN work_jobs j ON j.id = s.job_id
LEFT JOIN accounts a ON a.id = s.account_id
WHERE s.id = ?
''',
      [id],
    );
    if (rows.isEmpty) return null;
    final deductionRows = await db.query(
      'salary_deductions',
      where: 'slip_id = ?',
      whereArgs: [id],
      orderBy: 'sort_order, id',
    );
    return _slipFromRow(rows.first, [
      for (final row in deductionRows) _deductionFromRow(row),
    ]);
  }

  SalarySlip _slipFromRow(
    Map<String, Object?> row,
    List<SalaryDeduction> deductions,
  ) {
    return SalarySlip(
      id: row['id'] as int,
      period: row['period'] as String,
      jobId: row['job_id'] as int?,
      jobCompany: row['job_company'] as String?,
      employerName: row['employer_name'] as String,
      expectedMinor: row['expected_minor'] as int,
      actualReceivedMinor: row['actual_received_minor'] as int?,
      receivedOn: row['received_on'] as String?,
      accountId: row['account_id'] as int?,
      accountName: row['account_name'] as String?,
      transactionId: row['transaction_id'] as int?,
      status: SalarySlipStatus.fromCode(row['status'] as String),
      note: row['note'] as String?,
      deductions: deductions,
    );
  }

  SalaryDeduction _deductionFromRow(Map<String, Object?> row) {
    return SalaryDeduction(
      id: row['id'] as int,
      name: row['name'] as String,
      amountMinor: row['amount_minor'] as int,
      sortOrder: row['sort_order'] as int,
    );
  }

  /// Adds an expected slip. No money moves. One slip per period
  /// per job (UNIQUE); with no job, one per period per employer
  /// name (app-level guard — SQLite UNIQUE lets NULL jobs repeat).
  Future<int> addSlip({
    required String period,
    int? jobId,
    required String employerName,
    required int expectedMinor,
    List<SalaryDeduction> deductions = const [],
    int? plannedAccountId,
    String? note,
  }) async {
    final clean = _validateSlip(
      period: period,
      employerName: employerName,
      expectedMinor: expectedMinor,
      deductions: deductions,
    );
    final db = await _appDatabase.database;
    try {
      return await db.transaction((txn) async {
        await _validateJob(txn, jobId);
        if (plannedAccountId != null) {
          await _validateAccount(txn, plannedAccountId);
        }
        await _ensureNoDuplicate(
          txn,
          period: period,
          jobId: jobId,
          employerName: clean.employer,
          exceptId: null,
        );
        final id = await txn.insert('salary_slips', {
          'period': period,
          'job_id': jobId,
          'employer_name': clean.employer,
          'expected_minor': expectedMinor,
          'account_id': plannedAccountId,
          'status': 'expected',
          'note': _cleanText(note),
        });
        await _writeDeductions(txn, id, clean.deductions);
        return id;
      });
    } on DatabaseException catch (error) {
      throw _translate(error);
    }
  }

  /// Edits a slip and its deduction lines in one transaction.
  ///
  /// For a RECEIVED slip the actual amount, received date and
  /// account may also change here; when an income transaction is
  /// linked it is updated to match in the same transaction (its
  /// category and note stay as they were, except a slip-created
  /// note follows the employer/period). The account cannot be
  /// cleared while an income is linked — undo "received" first,
  /// which unlinks it.
  Future<void> updateSlip({
    required int id,
    required String period,
    int? jobId,
    required String employerName,
    required int expectedMinor,
    List<SalaryDeduction> deductions = const [],
    String? note,
    int? actualReceivedMinor,
    String? receivedOn,
    int? accountId,
  }) async {
    final clean = _validateSlip(
      period: period,
      employerName: employerName,
      expectedMinor: expectedMinor,
      deductions: deductions,
    );
    final db = await _appDatabase.database;
    try {
      await db.transaction((txn) async {
        final current = await _slipRow(txn, id);
        await _validateJob(txn, jobId);
        await _ensureNoDuplicate(
          txn,
          period: period,
          jobId: jobId,
          employerName: clean.employer,
          exceptId: id,
        );
        final isReceived = current['status'] == 'received';
        final transactionId = current['transaction_id'] as int?;
        final values = <String, Object?>{
          'period': period,
          'job_id': jobId,
          'employer_name': clean.employer,
          'expected_minor': expectedMinor,
          'note': _cleanText(note),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        };
        if (isReceived) {
          final actual = actualReceivedMinor;
          final date = receivedOn;
          if (actual == null || date == null) {
            throw const InvalidSalarySlipException(
              'A received slip needs the amount and the date it arrived.',
            );
          }
          _validateReceived(actualMinor: actual, receivedOn: date);
          if (transactionId != null) {
            if (accountId == null) {
              throw const InvalidSalarySlipException(
                'This slip has a linked income entry, so the account '
                'cannot be cleared here. Undo "received" first — that '
                'unlinks the income without deleting it.',
              );
            }
            if (actual <= 0) {
              throw const InvalidSalarySlipException(
                'The linked income cannot become zero. Undo "received" '
                'first if no money arrived.',
              );
            }
            await _validateAccount(
              txn,
              accountId,
              keepAccountId: current['account_id'] as int?,
            );
            await _updateLinkedTransaction(
              txn,
              transactionId: transactionId,
              amountMinor: actual,
              accountId: accountId,
              receivedOn: date,
              employerName: clean.employer,
              period: period,
            );
          } else if (accountId != null) {
            await _validateAccount(
              txn,
              accountId,
              keepAccountId: current['account_id'] as int?,
            );
          }
          values['actual_received_minor'] = actual;
          values['received_on'] = date;
          values['account_id'] = accountId;
        } else {
          // Expected slip: accountId is only the planned account.
          if (accountId != null) {
            await _validateAccount(
              txn,
              accountId,
              keepAccountId: current['account_id'] as int?,
            );
          }
          values['account_id'] = accountId;
        }
        await txn.update(
          'salary_slips',
          values,
          where: 'id = ?',
          whereArgs: [id],
        );
        await txn.delete(
          'salary_deductions',
          where: 'slip_id = ?',
          whereArgs: [id],
        );
        await _writeDeductions(txn, id, clean.deductions);
      });
    } on DatabaseException catch (error) {
      throw _translate(error);
    }
  }

  /// What the Mark received sheet shows before the user chooses:
  /// unlinked income that could be adopted, and money already
  /// recorded for this job+period by work receipts / recurring.
  Future<SalaryReceiveContext> getReceiveContext(SalarySlip slip) async {
    final db = await _appDatabase.database;
    final from = SalaryPeriod.firstDay(slip.period);
    final to = SalaryPeriod.windowEnd(slip.period);
    final today = AppDates.today();
    final candidateRows = await db.rawQuery(
      '''
SELECT t.id, t.amount_minor, t.occurred_on, t.account_id, t.note,
       a.name AS account_name, c.name AS category_name
FROM transactions t
JOIN accounts a ON a.id = t.account_id
LEFT JOIN categories c ON c.id = t.category_id
WHERE t.type = 'income'
  AND a.currency_code = ?
  AND t.occurred_on BETWEEN ? AND ?
  AND t.occurred_on <= ?
  AND NOT EXISTS (SELECT 1 FROM work_receipts r WHERE r.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM recurring_occurrences o WHERE o.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM salary_slips s WHERE s.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM remittances r WHERE r.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM loans l WHERE l.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM loan_payments p WHERE p.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM bill_payments b WHERE b.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM cash_reconciliations x WHERE x.transaction_id = t.id)
ORDER BY t.occurred_on DESC, t.id DESC
''',
      [currencyCode, from, to, today],
    );
    final candidates = [
      for (final row in candidateRows)
        SalaryIncomeCandidate(
          transactionId: row['id'] as int,
          amountMinor: row['amount_minor'] as int,
          occurredOn: row['occurred_on'] as String,
          accountId: row['account_id'] as int,
          accountName: row['account_name'] as String,
          categoryName: row['category_name'] as String?,
          note: row['note'] as String?,
        ),
    ];

    // Work receipts for the same job whose work or payment falls in
    // the window. With no job on the slip, only no-job entries are
    // matched, so another job's pay never triggers the warning.
    final receiptRows = await db.rawQuery(
      '''
SELECT COUNT(*) AS c,
       COALESCE(SUM(r.amount_minor), 0) AS total,
       COALESCE(SUM(CASE WHEN r.transaction_id IS NOT NULL
                         THEN r.amount_minor ELSE 0 END), 0) AS posted
FROM work_receipts r
JOIN work_entries e ON e.id = r.work_entry_id
WHERE ${slip.jobId == null ? 'e.job_id IS NULL' : 'e.job_id = ?'}
  AND (substr(e.work_date, 1, 7) = ? OR r.received_on BETWEEN ? AND ?)
''',
      [if (slip.jobId != null) slip.jobId, slip.period, from, to],
    );
    final recurringRows = await db.rawQuery(
      '''
SELECT COUNT(*) AS c, COALESCE(SUM(t.amount_minor), 0) AS total,
       GROUP_CONCAT(rr.title, ', ') AS titles
FROM recurring_occurrences o
JOIN recurring_rules rr ON rr.id = o.rule_id
JOIN transactions t ON t.id = o.transaction_id
WHERE o.period = ? AND o.status = 'confirmed' AND rr.kind = 'income'
''',
      [slip.period],
    );
    final receipt = receiptRows.first;
    final recurring = recurringRows.first;
    final titles = (recurring['titles'] as String?)?.split(', ') ?? const [];
    return SalaryReceiveContext(
      candidates: candidates,
      alreadyRecorded: SalaryAlreadyRecorded(
        workReceiptCount: (receipt['c'] as num).toInt(),
        workReceiptTotalMinor: (receipt['total'] as num).toInt(),
        workReceiptPostedMinor: (receipt['posted'] as num).toInt(),
        recurringCount: (recurring['c'] as num).toInt(),
        recurringTotalMinor: (recurring['total'] as num).toInt(),
        recurringTitles: titles,
      ),
    );
  }

  /// Marks a slip received under the user's explicit income choice.
  ///
  /// - linkExisting: [linkTransactionId] is adopted; the slip's
  ///   actual/date/account are taken FROM that transaction, so the
  ///   two can never disagree. The transaction must still be
  ///   unlinked income in a QAR account (re-checked here, inside
  ///   the transaction, not just in the picker).
  /// - alreadyRecorded: posts nothing; [actualMinor]/[receivedOn]
  ///   record what arrived and [accountId] is information only.
  /// - createNew: creates exactly one income transaction
  ///   (category "Salary") of [actualMinor] into [accountId] on
  ///   [receivedOn].
  Future<void> markReceived({
    required int slipId,
    required SalaryIncomeChoice choice,
    int? actualMinor,
    String? receivedOn,
    int? accountId,
    int? linkTransactionId,
  }) async {
    final db = await _appDatabase.database;
    try {
      await db.transaction((txn) async {
        final current = await _slipRow(txn, slipId);
        if (current['status'] == 'received') {
          throw const InvalidSalarySlipException(
            'This slip is already marked received. Edit it instead.',
          );
        }
        final now = DateTime.now().toUtc().toIso8601String();
        switch (choice) {
          case SalaryIncomeChoice.linkExisting:
            if (linkTransactionId == null) {
              throw const InvalidSalarySlipException(
                'Choose the income entry to link, or pick another option.',
              );
            }
            final linked = await _adoptableTransaction(txn, linkTransactionId);
            await txn.update(
              'salary_slips',
              {
                'status': 'received',
                'actual_received_minor': linked['amount_minor'],
                'received_on': linked['occurred_on'],
                'account_id': linked['account_id'],
                'transaction_id': linkTransactionId,
                'updated_at': now,
              },
              where: 'id = ?',
              whereArgs: [slipId],
            );
          case SalaryIncomeChoice.alreadyRecorded:
            final actual = actualMinor;
            final date = receivedOn;
            if (actual == null || date == null) {
              throw const InvalidSalarySlipException(
                'Enter the amount received and the date it arrived.',
              );
            }
            _validateReceived(actualMinor: actual, receivedOn: date);
            if (accountId != null) await _validateAccount(txn, accountId);
            await txn.update(
              'salary_slips',
              {
                'status': 'received',
                'actual_received_minor': actual,
                'received_on': date,
                'account_id': accountId,
                'transaction_id': null,
                'updated_at': now,
              },
              where: 'id = ?',
              whereArgs: [slipId],
            );
          case SalaryIncomeChoice.createNew:
            final actual = actualMinor;
            final date = receivedOn;
            if (actual == null || date == null) {
              throw const InvalidSalarySlipException(
                'Enter the amount received and the date it arrived.',
              );
            }
            _validateReceived(actualMinor: actual, receivedOn: date);
            if (actual <= 0) {
              throw const InvalidSalarySlipException(
                'No money arrived, so there is no income to add. '
                'Choose "already recorded / no new income" instead.',
              );
            }
            if (accountId == null) {
              throw const InvalidSalarySlipException(
                'Choose the account the salary went into.',
              );
            }
            await _validateAccount(txn, accountId);
            final categoryId = await _ensureSalaryCategory(txn);
            final transactionId = await txn.insert('transactions', {
              'type': 'income',
              'amount_minor': actual,
              'account_id': accountId,
              'to_account_id': null,
              'category_id': categoryId,
              'occurred_on': date,
              'note':
                  'Salary slip — ${current['employer_name']} '
                  '(${current['period']})',
            });
            await txn.update(
              'salary_slips',
              {
                'status': 'received',
                'actual_received_minor': actual,
                'received_on': date,
                'account_id': accountId,
                'transaction_id': transactionId,
                'updated_at': now,
              },
              where: 'id = ?',
              whereArgs: [slipId],
            );
        }
      });
    } on DatabaseException catch (error) {
      throw _translate(error);
    }
  }

  /// Back to expected: clears actual/date and UNLINKS the income
  /// transaction without deleting it (see header). The account is
  /// kept as the planned account. Returns the unlinked income
  /// amount, or null when nothing was linked, so the UI can say
  /// exactly what happened to the money.
  Future<int?> undoReceived(int slipId) async {
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final current = await _slipRow(txn, slipId);
      if (current['status'] != 'received') {
        throw const InvalidSalarySlipException(
          'This slip is not marked received.',
        );
      }
      final unlinked = await _linkedAmount(txn, current);
      await txn.update(
        'salary_slips',
        {
          'status': 'expected',
          'actual_received_minor': null,
          'received_on': null,
          'transaction_id': null,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [slipId],
      );
      return unlinked;
    });
  }

  /// Deletes the slip and its deductions in one transaction. A
  /// linked income transaction is unlinked by the deletion, never
  /// deleted (see header); its amount is returned for the message.
  Future<int?> deleteSlip(int slipId) async {
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final current = await _slipRow(txn, slipId);
      final unlinked = await _linkedAmount(txn, current);
      await txn.delete(
        'salary_deductions',
        where: 'slip_id = ?',
        whereArgs: [slipId],
      );
      await txn.delete('salary_slips', where: 'id = ?', whereArgs: [slipId]);
      return unlinked;
    });
  }

  // -------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------

  Future<int?> _linkedAmount(
    Transaction txn,
    Map<String, Object?> slipRow,
  ) async {
    final transactionId = slipRow['transaction_id'] as int?;
    if (transactionId == null) return null;
    final rows = await txn.query(
      'transactions',
      columns: ['amount_minor'],
      where: 'id = ?',
      whereArgs: [transactionId],
    );
    return rows.isEmpty ? null : rows.first['amount_minor'] as int;
  }

  /// The transaction to adopt, re-validated inside the write
  /// transaction: income, QAR account, not already owned by any
  /// other record. This is the guard that makes double-counting
  /// impossible even if the picker list went stale.
  Future<Map<String, Object?>> _adoptableTransaction(
    Transaction txn,
    int transactionId,
  ) async {
    final rows = await txn.rawQuery(
      '''
SELECT t.amount_minor, t.occurred_on, t.account_id
FROM transactions t
JOIN accounts a ON a.id = t.account_id
WHERE t.id = ? AND t.type = 'income' AND a.currency_code = ?
  AND NOT EXISTS (SELECT 1 FROM work_receipts r WHERE r.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM recurring_occurrences o WHERE o.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM salary_slips s WHERE s.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM remittances r WHERE r.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM loans l WHERE l.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM loan_payments p WHERE p.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM bill_payments b WHERE b.transaction_id = t.id)
  AND NOT EXISTS (SELECT 1 FROM cash_reconciliations x WHERE x.transaction_id = t.id)
''',
      [transactionId, currencyCode],
    );
    if (rows.isEmpty) {
      throw const InvalidSalarySlipException(
        'That income entry can no longer be linked (it may already '
        'belong to another record). Refresh and choose again.',
      );
    }
    final row = rows.first;
    _validateReceived(
      actualMinor: row['amount_minor'] as int,
      receivedOn: row['occurred_on'] as String,
    );
    return row;
  }

  Future<void> _updateLinkedTransaction(
    Transaction txn, {
    required int transactionId,
    required int amountMinor,
    required int accountId,
    required String receivedOn,
    required String employerName,
    required String period,
  }) async {
    final rows = await txn.query(
      'transactions',
      columns: ['note'],
      where: 'id = ?',
      whereArgs: [transactionId],
    );
    if (rows.isEmpty) {
      throw const InvalidSalarySlipException(
        'The linked income entry no longer exists. Undo "received" '
        'and mark it again.',
      );
    }
    final note = rows.first['note'] as String?;
    final values = <String, Object?>{
      'amount_minor': amountMinor,
      'account_id': accountId,
      'occurred_on': receivedOn,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    // Only a note this module wrote follows the slip; an adopted
    // manual entry keeps the user's own words.
    if (note != null && note.startsWith('Salary slip — ')) {
      values['note'] = 'Salary slip — $employerName ($period)';
    }
    await txn.update(
      'transactions',
      values,
      where: 'id = ?',
      whereArgs: [transactionId],
    );
  }

  Future<int> _ensureSalaryCategory(Transaction txn) async {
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

  Future<Map<String, Object?>> _slipRow(Transaction txn, int id) async {
    final rows = await txn.query(
      'salary_slips',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (rows.isEmpty) {
      throw const InvalidSalarySlipException(
        'This salary slip no longer exists. Refresh the list and try again.',
      );
    }
    return rows.first;
  }

  Future<void> _ensureNoDuplicate(
    Transaction txn, {
    required String period,
    required int? jobId,
    required String employerName,
    required int? exceptId,
  }) async {
    final rows = jobId != null
        ? await txn.query(
            'salary_slips',
            columns: ['id'],
            where: 'period = ? AND job_id = ?',
            whereArgs: [period, jobId],
          )
        : await txn.query(
            'salary_slips',
            columns: ['id'],
            where:
                'period = ? AND job_id IS NULL AND '
                'employer_name = ? COLLATE NOCASE',
            whereArgs: [period, employerName],
          );
    if (rows.any((row) => row['id'] != exceptId)) {
      throw InvalidSalarySlipException(
        'A salary slip for ${SalaryPeriod.label(period)} already exists '
        'for this ${jobId != null ? 'job' : 'employer'}. '
        'Edit that slip instead of adding it again.',
      );
    }
  }

  Future<void> _writeDeductions(
    Transaction txn,
    int slipId,
    List<SalaryDeduction> deductions,
  ) async {
    for (var i = 0; i < deductions.length; i++) {
      await txn.insert('salary_deductions', {
        'slip_id': slipId,
        'name': deductions[i].name,
        'amount_minor': deductions[i].amountMinor,
        'sort_order': i,
      });
    }
  }

  ({String employer, List<SalaryDeduction> deductions}) _validateSlip({
    required String period,
    required String employerName,
    required int expectedMinor,
    required List<SalaryDeduction> deductions,
  }) {
    if (!SalaryPeriod.isValid(period)) {
      throw const InvalidSalarySlipException('Choose a valid month.');
    }
    final employer = employerName.trim();
    if (employer.isEmpty) {
      throw const InvalidSalarySlipException('Enter the employer name.');
    }
    if (expectedMinor < 0) {
      throw const InvalidSalarySlipException(
        'The expected amount cannot be negative.',
      );
    }
    final clean = <SalaryDeduction>[];
    var total = 0;
    for (final deduction in deductions) {
      final name = deduction.name.trim();
      if (name.isEmpty) {
        throw const InvalidSalarySlipException(
          'Every deduction needs a name, or remove that line.',
        );
      }
      if (deduction.amountMinor <= 0) {
        throw const InvalidSalarySlipException(
          'Every deduction amount must be greater than zero, '
          'or remove that line.',
        );
      }
      total += deduction.amountMinor;
      clean.add(
        SalaryDeduction(name: name, amountMinor: deduction.amountMinor),
      );
    }
    if (total > expectedMinor) {
      throw const InvalidSalarySlipException(
        'The deductions are more than the expected (gross) amount. '
        'Expected is the amount before deductions — check both.',
      );
    }
    return (employer: employer, deductions: clean);
  }

  void _validateReceived({
    required int actualMinor,
    required String receivedOn,
  }) {
    if (actualMinor < 0) {
      throw const InvalidSalarySlipException(
        'The amount received cannot be negative.',
      );
    }
    if (!AppDates.isValidDbDate(receivedOn)) {
      throw const InvalidSalarySlipException(
        'The received date is not a real date.',
      );
    }
    if (receivedOn.compareTo(AppDates.today()) > 0) {
      throw const InvalidSalarySlipException(
        'The received date cannot be in the future — '
        'mark it received when the money arrives.',
      );
    }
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
      throw const InvalidSalarySlipException(
        'The chosen job no longer exists. Please choose another one.',
      );
    }
  }

  Future<void> _validateAccount(
    Transaction txn,
    int accountId, {
    int? keepAccountId,
  }) async {
    final rows = await txn.query(
      'accounts',
      columns: ['is_archived', 'currency_code'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (rows.isEmpty) {
      throw const InvalidSalarySlipException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (rows.first['currency_code'] != currencyCode) {
      throw const InvalidSalarySlipException(
        'Salary is in QAR, so choose a QAR account.',
      );
    }
    if (rows.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidSalarySlipException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
  }

  Exception _translate(DatabaseException error) {
    if (error.isUniqueConstraintError()) {
      return const InvalidSalarySlipException(
        'A salary slip for this month and job already exists. '
        'Edit that slip instead of adding it again.',
      );
    }
    return error;
  }

  String? _cleanText(String? text) {
    final clean = text?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
