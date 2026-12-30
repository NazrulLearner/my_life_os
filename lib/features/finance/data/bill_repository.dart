import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/bill.dart';
import '../domain/transaction_type.dart';

/// A bill change that is not allowed. [message] is safe to show.
class InvalidBillException implements Exception {
  const InvalidBillException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes bills and their payments
/// in SQLite (schema v12 tables).
///
/// Accounting: a bill alone moves no money. Marking a period
/// paid writes ONE expense transaction (the bill's category,
/// the actual amount, the chosen account, the paid date) and
/// the bill_payments row in ONE database transaction, after
/// re-checking inside that transaction that the period is not
/// already paid — and UNIQUE(bill_id, period_key) is the final
/// guard, so a period can never be paid (or counted) twice.
/// Deleting a payment deletes its expense in the same
/// transaction, reversing the balance exactly. The expense is
/// blocked from edit/delete in Finance (see
/// TransactionRepository), so the record and the balance can
/// never disagree.
///
/// Editing a bill never alters past payments. Once payments
/// exist, the category, frequency and first due date are locked:
/// the backup cross-check ties every payment's expense to the
/// bill's category and its period key to the frequency, so
/// changing them under recorded payments would make the history
/// (and a restored backup) wrong. The account may move only to
/// another account of the same currency, for the same reason.
/// Name, amount/estimate, remind days, active flag and note can
/// always be corrected; they only affect future periods.
///
/// Deleting a bill is allowed only when it has no payments. A
/// bill with history is deactivated instead: future dues and
/// reminders stop, the paid history (and its expenses) stays.
class BillRepository {
  BillRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _billColumns = '''
b.id, b.name, b.amount_minor, b.is_variable, b.account_id,
b.category_id, b.frequency, b.anchor_date, b.remind_days_before,
b.is_active, b.note,
a.name AS account_name, a.currency_code AS currency_code,
c.name AS category_name,
(SELECT COUNT(*) FROM bill_payments p WHERE p.bill_id = b.id)
  AS payment_count,
(SELECT MAX(p.paid_on) FROM bill_payments p WHERE p.bill_id = b.id)
  AS last_paid_on
''';

  static const String _paymentColumns = '''
p.id, p.bill_id, p.period_key, p.due_on, p.amount_minor,
p.account_id, p.transaction_id, p.paid_on, p.note,
a.name AS account_name
''';

  /// All bills (active first, then name) with all their
  /// payments: the calendar derives every state from this.
  Future<BillOverview> getOverview() async {
    final db = await _appDatabase.database;
    final billRows = await db.rawQuery('''
SELECT $_billColumns
FROM bills b
JOIN accounts a ON a.id = b.account_id
JOIN categories c ON c.id = b.category_id
ORDER BY b.is_active DESC, b.name COLLATE NOCASE, b.id
''');
    final paymentRows = await db.rawQuery('''
SELECT $_paymentColumns
FROM bill_payments p
JOIN accounts a ON a.id = p.account_id
ORDER BY p.due_on DESC, p.id DESC
''');
    return BillOverview(
      bills: billRows.map(_billFromRow).toList(),
      payments: paymentRows.map(_paymentFromRow).toList(),
    );
  }

  /// One bill with its payment history (newest due first), or
  /// null when it no longer exists.
  Future<BillDetail?> getDetail(int billId) async {
    final db = await _appDatabase.database;
    final billRows = await db.rawQuery(
      '''
SELECT $_billColumns
FROM bills b
JOIN accounts a ON a.id = b.account_id
JOIN categories c ON c.id = b.category_id
WHERE b.id = ?
''',
      [billId],
    );
    if (billRows.isEmpty) return null;
    final paymentRows = await db.rawQuery(
      '''
SELECT $_paymentColumns
FROM bill_payments p
JOIN accounts a ON a.id = p.account_id
WHERE p.bill_id = ?
ORDER BY p.due_on DESC, p.id DESC
''',
      [billId],
    );
    return BillDetail(
      bill: _billFromRow(billRows.first),
      payments: paymentRows.map(_paymentFromRow).toList(),
    );
  }

  Bill _billFromRow(Map<String, Object?> row) {
    return Bill(
      id: row['id'] as int,
      name: row['name'] as String,
      amountMinor: row['amount_minor'] as int?,
      isVariable: row['is_variable'] == 1,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      currencyCode: row['currency_code'] as String,
      categoryId: row['category_id'] as int,
      categoryName: row['category_name'] as String,
      frequency: BillFrequency.fromCode(row['frequency'] as String),
      anchorDate: row['anchor_date'] as String,
      remindDaysBefore: (row['remind_days_before'] as num).toInt(),
      isActive: row['is_active'] == 1,
      note: row['note'] as String?,
      paymentCount: (row['payment_count'] as num).toInt(),
      lastPaidOn: row['last_paid_on'] as String?,
    );
  }

  BillPayment _paymentFromRow(Map<String, Object?> row) {
    return BillPayment(
      id: row['id'] as int,
      billId: row['bill_id'] as int,
      periodKey: row['period_key'] as String,
      dueOn: row['due_on'] as String,
      amountMinor: row['amount_minor'] as int,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      transactionId: row['transaction_id'] as int,
      paidOn: row['paid_on'] as String,
      note: row['note'] as String?,
    );
  }

  BillInput _check({
    required String name,
    int? amountMinor,
    required bool isVariable,
    required int accountId,
    required int categoryId,
    required BillFrequency frequency,
    required String anchorDate,
    required int remindDaysBefore,
    required bool isActive,
    String? note,
  }) {
    try {
      return BillInput.check(
        name: name,
        amountMinor: amountMinor,
        isVariable: isVariable,
        accountId: accountId,
        categoryId: categoryId,
        frequency: frequency,
        anchorDate: anchorDate,
        remindDaysBefore: remindDaysBefore,
        isActive: isActive,
        note: note,
      );
    } on ArgumentError catch (error) {
      throw InvalidBillException(error.message as String);
    }
  }

  Map<String, Object?> _values(BillInput input) => {
    'name': input.name,
    'amount_minor': input.amountMinor,
    'is_variable': input.isVariable ? 1 : 0,
    'account_id': input.accountId,
    'category_id': input.categoryId,
    'frequency': input.frequency.code,
    'anchor_date': input.anchorDate,
    'remind_days_before': input.remindDaysBefore,
    'is_active': input.isActive ? 1 : 0,
    'note': input.note,
  };

  /// Adds a bill and returns its id. A bill alone moves no
  /// money; only Mark paid creates an expense.
  Future<int> addBill({
    required String name,
    int? amountMinor,
    required bool isVariable,
    required int accountId,
    required int categoryId,
    required BillFrequency frequency,
    required String anchorDate,
    required int remindDaysBefore,
    required bool isActive,
    String? note,
  }) async {
    final input = _check(
      name: name,
      amountMinor: amountMinor,
      isVariable: isVariable,
      accountId: accountId,
      categoryId: categoryId,
      frequency: frequency,
      anchorDate: anchorDate,
      remindDaysBefore: remindDaysBefore,
      isActive: isActive,
      note: note,
    );
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      await _validateAccount(txn, input.accountId);
      await _validateCategory(txn, input.categoryId);
      return txn.insert('bills', _values(input));
    });
  }

  /// Edits a bill. Past payments are never touched; see the
  /// class comment for what locks once payments exist.
  Future<void> updateBill({
    required int id,
    required String name,
    int? amountMinor,
    required bool isVariable,
    required int accountId,
    required int categoryId,
    required BillFrequency frequency,
    required String anchorDate,
    required int remindDaysBefore,
    required bool isActive,
    String? note,
  }) async {
    final input = _check(
      name: name,
      amountMinor: amountMinor,
      isVariable: isVariable,
      accountId: accountId,
      categoryId: categoryId,
      frequency: frequency,
      anchorDate: anchorDate,
      remindDaysBefore: remindDaysBefore,
      isActive: isActive,
      note: note,
    );
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final current = await _readBillRow(txn, id);
      final paymentCount = await _paymentCount(txn, id);
      if (paymentCount > 0 &&
          (current['category_id'] != input.categoryId ||
              current['frequency'] != input.frequency.code ||
              current['anchor_date'] != input.anchorDate)) {
        throw const InvalidBillException(
          'This bill already has payments, so its category, '
          'frequency and first due date cannot be changed. '
          'Changing them would make the paid history wrong. '
          'Deactivate this bill and add a new one instead.',
        );
      }
      // The account it already sits on may stay even if archived
      // since; moving to a different archived account is refused.
      final account = await _validateAccount(
        txn,
        input.accountId,
        keepAccountId: current['account_id'] as int,
      );
      if (paymentCount > 0) {
        final currentAccount = await _validateAccount(
          txn,
          current['account_id'] as int,
          keepAccountId: current['account_id'] as int,
        );
        if (account.currencyCode != currentAccount.currencyCode) {
          throw InvalidBillException(
            'This bill already has payments in '
            '${currentAccount.currencyCode}, so it cannot move to '
            'a ${account.currencyCode} account. Deactivate this '
            'bill and add a new one instead.',
          );
        }
      }
      await _validateCategory(
        txn,
        input.categoryId,
        keepCategoryId: current['category_id'] as int,
      );
      await txn.update(
        'bills',
        {
          ..._values(input),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Turns a bill on or off. Deactivating stops future dues,
  /// overdue warnings and reminders; the payment history and
  /// its expenses stay exactly as they are.
  Future<void> setBillActive(int id, bool isActive) async {
    final db = await _appDatabase.database;
    final changed = await db.update(
      'bills',
      {
        'is_active': isActive ? 1 : 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (changed == 0) {
      throw const InvalidBillException(
        'This bill no longer exists. Refresh and try again.',
      );
    }
  }

  /// Deletes a bill that has NO payments. A bill with payment
  /// history cannot be deleted here — deactivating it keeps the
  /// history and its expenses honest.
  Future<void> deleteBill(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await _readBillRow(txn, id);
      final paymentCount = await _paymentCount(txn, id);
      if (paymentCount > 0) {
        throw InvalidBillException(
          'This bill has $paymentCount payment(s) in its history, '
          'so it cannot be deleted. Deactivate it instead: '
          'future dues stop and the history stays.',
        );
      }
      await txn.delete('bills', where: 'id = ?', whereArgs: [id]);
    });
  }

  /// Marks one period paid: writes the expense transaction and
  /// the payment row together, or neither.
  ///
  /// [dueOn] must be a real due date of the bill; the period key
  /// is derived from it here, never trusted from the screen.
  /// Paying early (before the due date) is fine; the paid date
  /// itself cannot be in the future. The account must be in the
  /// bill's currency, like a Dena-Paona payment.
  Future<void> markPaid({
    required int billId,
    required String dueOn,
    required int amountMinor,
    required int accountId,
    required String paidOn,
    String? note,
  }) async {
    final String? cleanNote;
    try {
      cleanNote = BillInput.checkPayment(
        amountMinor: amountMinor,
        accountId: accountId,
        paidOn: paidOn,
        today: AppDates.today(),
        note: note,
      );
    } on ArgumentError catch (error) {
      throw InvalidBillException(error.message as String);
    }
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final bill = await _readBillRow(txn, billId);
      final frequency = BillFrequency.fromCode(bill['frequency'] as String);
      if (!isBillDueDate(
        frequency: frequency,
        anchorDate: bill['anchor_date'] as String,
        dueOn: dueOn,
      )) {
        throw const InvalidBillException(
          'That is not a due date of this bill. Refresh the '
          'calendar and try again.',
        );
      }
      final periodKey = billPeriodKey(frequency, dueOn);
      // Re-check inside the writing transaction, so two quick
      // saves cannot both slip past; UNIQUE is the final guard.
      final existing = await txn.query(
        'bill_payments',
        columns: ['id'],
        where: 'bill_id = ? AND period_key = ?',
        whereArgs: [billId, periodKey],
        limit: 1,
      );
      if (existing.isNotEmpty) {
        throw InvalidBillException(
          '${bill['name']} is already paid for this period '
          '(due ${AppDates.display(AppDates.fromDb(dueOn))}). '
          'A period can be paid only once.',
        );
      }
      final billAccount = await _validateAccount(
        txn,
        bill['account_id'] as int,
        keepAccountId: bill['account_id'] as int,
      );
      final account = await _validateAccount(txn, accountId);
      if (account.currencyCode != billAccount.currencyCode) {
        throw InvalidBillException(
          'This bill is in ${billAccount.currencyCode}, so it '
          'must be paid from a ${billAccount.currencyCode} '
          'account. Mixing currencies would make the amount wrong.',
        );
      }
      await _validateCategory(
        txn,
        bill['category_id'] as int,
        keepCategoryId: bill['category_id'] as int,
      );
      final transactionId = await txn.insert('transactions', {
        'type': TransactionType.expense.code,
        'amount_minor': amountMinor,
        'account_id': accountId,
        'to_account_id': null,
        'category_id': bill['category_id'],
        'occurred_on': paidOn,
        'note':
            'Bill payment: ${bill['name']}'
            '${cleanNote == null ? '' : ' — $cleanNote'}',
      });
      try {
        await txn.insert('bill_payments', {
          'bill_id': billId,
          'period_key': periodKey,
          'due_on': dueOn,
          'amount_minor': amountMinor,
          'account_id': accountId,
          'transaction_id': transactionId,
          'paid_on': paidOn,
          'note': cleanNote,
        });
      } on DatabaseException catch (error) {
        // UNIQUE(bill_id, period_key) fired: the whole database
        // transaction (expense included) rolls back.
        if (error.toString().contains('UNIQUE')) {
          throw InvalidBillException(
            '${bill['name']} is already paid for this period. '
            'A period can be paid only once.',
          );
        }
        rethrow;
      }
    });
  }

  /// Deletes one payment and its expense together, so the
  /// period opens again and the balance reverses exactly.
  Future<void> deletePayment(int paymentId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'bill_payments',
        columns: ['transaction_id'],
        where: 'id = ?',
        whereArgs: [paymentId],
      );
      if (rows.isEmpty) {
        throw const InvalidBillException(
          'This payment no longer exists. Refresh and try again.',
        );
      }
      // Payment first: it references the transaction
      // (ON DELETE RESTRICT).
      await txn.delete(
        'bill_payments',
        where: 'id = ?',
        whereArgs: [paymentId],
      );
      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [rows.first['transaction_id']],
      );
    });
  }

  // -------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------

  Future<Map<String, Object?>> _readBillRow(Transaction txn, int id) async {
    final rows = await txn.query('bills', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) {
      throw const InvalidBillException(
        'This bill no longer exists. Refresh and try again.',
      );
    }
    return rows.first;
  }

  Future<int> _paymentCount(Transaction txn, int billId) async {
    final rows = await txn.rawQuery(
      'SELECT COUNT(*) AS c FROM bill_payments WHERE bill_id = ?',
      [billId],
    );
    return (rows.first['c'] as num).toInt();
  }

  /// The account must exist and (unless it is the one already
  /// used) not be archived. Returns its currency.
  Future<({String currencyCode})> _validateAccount(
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
      throw const InvalidBillException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (rows.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidBillException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
    return (currencyCode: rows.first['currency_code'] as String);
  }

  /// The category must exist, be an EXPENSE category (a bill
  /// payment is an expense; the backup cross-check enforces the
  /// same), and (unless it is the one already used) not be
  /// archived.
  Future<void> _validateCategory(
    Transaction txn,
    int categoryId, {
    int? keepCategoryId,
  }) async {
    final rows = await txn.query(
      'categories',
      columns: ['kind', 'is_archived'],
      where: 'id = ?',
      whereArgs: [categoryId],
    );
    if (rows.isEmpty) {
      throw const InvalidBillException(
        'The chosen category no longer exists. Please choose another one.',
      );
    }
    if (rows.first['kind'] != TransactionType.expense.code) {
      throw const InvalidBillException(
        'A bill needs an expense category, because paying it '
        'records an expense.',
      );
    }
    if (rows.first['is_archived'] == 1 && categoryId != keepCategoryId) {
      throw const InvalidBillException(
        'The chosen category is archived. Please choose an active category.',
      );
    }
  }
}
