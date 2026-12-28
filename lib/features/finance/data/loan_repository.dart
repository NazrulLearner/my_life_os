import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import '../domain/loan.dart';
import '../domain/transaction_type.dart';

/// A Dena-Paona change that is not allowed. [message] is safe to show.
class InvalidLoanException implements Exception {
  const InvalidLoanException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes Dena-Paona loans in SQLite.
///
/// Accounting: every loan owns ONE transaction (gave -> `loan_out`,
/// took -> `loan_in`) and every payment owns one the other way.
/// Those types move the account balance but are never income or
/// expense, so lending never inflates spending and a repayment
/// never inflates earning. Add, edit and delete always change the
/// loan/payment row and its transaction in ONE database
/// transaction, so the record and the balance can never disagree.
///
/// The remaining amount is calculated from the payments, never
/// stored. Overpayment is refused inside the same transaction that
/// would write the payment, after re-reading the paid total, so
/// two quick saves cannot both slip past the check.
class LoanRepository {
  LoanRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _loanColumns = '''
l.id, l.kind, l.person_name, l.amount_minor, l.currency_code,
l.account_id, l.transaction_id, l.occurred_on, l.due_on, l.note,
a.name AS account_name,
COALESCE((SELECT SUM(p.amount_minor) FROM loan_payments p
          WHERE p.loan_id = l.id), 0) AS paid_minor,
(SELECT COUNT(*) FROM loan_payments p WHERE p.loan_id = l.id)
  AS payment_count,
(SELECT MAX(p.paid_on) FROM loan_payments p WHERE p.loan_id = l.id)
  AS last_payment_on
''';

  /// All loans: open ones first (overdue and soonest due at the
  /// top), settled ones last, newest first inside each group.
  Future<List<Loan>> getLoans() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
SELECT $_loanColumns
FROM loans l
JOIN accounts a ON a.id = l.account_id
ORDER BY
  CASE WHEN COALESCE((SELECT SUM(p.amount_minor) FROM loan_payments p
                      WHERE p.loan_id = l.id), 0) >= l.amount_minor
       THEN 1 ELSE 0 END,
  CASE WHEN l.due_on IS NOT NULL AND l.due_on < ? THEN 0 ELSE 1 END,
  l.due_on IS NULL, l.due_on,
  l.occurred_on DESC, l.id DESC
''',
      [AppDates.today()],
    );
    return rows.map(_loanFromRow).toList();
  }

  /// One loan with its payments (oldest payment first), or null
  /// when it no longer exists.
  Future<LoanDetail?> getLoanDetail(int loanId) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
SELECT $_loanColumns
FROM loans l
JOIN accounts a ON a.id = l.account_id
WHERE l.id = ?
''',
      [loanId],
    );
    if (rows.isEmpty) return null;
    final paymentRows = await db.rawQuery(
      '''
SELECT p.id, p.loan_id, p.amount_minor, p.account_id,
       p.transaction_id, p.paid_on, p.note, a.name AS account_name
FROM loan_payments p
JOIN accounts a ON a.id = p.account_id
WHERE p.loan_id = ?
ORDER BY p.paid_on, p.id
''',
      [loanId],
    );
    return LoanDetail(
      loan: _loanFromRow(rows.first),
      payments: paymentRows.map(_paymentFromRow).toList(),
    );
  }

  /// Names lent to / borrowed from before, for form suggestions.
  Future<List<String>> getPastPersons() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT person_name, MAX(occurred_on) AS last_on
FROM loans
GROUP BY person_name COLLATE NOCASE
ORDER BY last_on DESC, person_name
''');
    return rows.map((row) => row['person_name'] as String).toList();
  }

  Loan _loanFromRow(Map<String, Object?> row) {
    return Loan(
      id: row['id'] as int,
      kind: LoanKind.fromCode(row['kind'] as String),
      personName: row['person_name'] as String,
      amountMinor: row['amount_minor'] as int,
      currencyCode: row['currency_code'] as String,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      transactionId: row['transaction_id'] as int,
      occurredOn: row['occurred_on'] as String,
      dueOn: row['due_on'] as String?,
      note: row['note'] as String?,
      paidMinor: (row['paid_minor'] as num).toInt(),
      paymentCount: (row['payment_count'] as num).toInt(),
      lastPaymentOn: row['last_payment_on'] as String?,
    );
  }

  LoanPayment _paymentFromRow(Map<String, Object?> row) {
    return LoanPayment(
      id: row['id'] as int,
      loanId: row['loan_id'] as int,
      amountMinor: row['amount_minor'] as int,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      transactionId: row['transaction_id'] as int,
      paidOn: row['paid_on'] as String,
      note: row['note'] as String?,
    );
  }

  /// Adds a loan and its balance transaction together.
  /// Returns the new loan id.
  Future<int> addLoan({
    required LoanKind kind,
    required String personName,
    required int amountMinor,
    required int accountId,
    required String occurredOn,
    String? dueOn,
    String? note,
  }) async {
    final person = _validateLoan(
      personName: personName,
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      dueOn: dueOn,
    );
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final account = await _validateAccount(txn, accountId);
      final transactionId = await _writeTransaction(
        txn,
        type: _principalType(kind),
        amountMinor: amountMinor,
        accountId: accountId,
        occurredOn: occurredOn,
        note: _principalNote(kind, person),
      );
      return txn.insert('loans', {
        'kind': kind.code,
        'person_name': person,
        'amount_minor': amountMinor,
        'currency_code': account.currencyCode,
        'account_id': accountId,
        'transaction_id': transactionId,
        'occurred_on': occurredOn,
        'due_on': dueOn,
        'note': _cleanNote(note),
      });
    });
  }

  /// Edits a loan and its transaction together.
  ///
  /// Once part payments exist, the kind, amount, account and date
  /// are locked: changing them under recorded payments would make
  /// the remaining amount (and the balance history) wrong. The
  /// person, due date and note can always be corrected. To change
  /// a locked field, delete the payments first, then edit.
  Future<void> updateLoan({
    required int id,
    required LoanKind kind,
    required String personName,
    required int amountMinor,
    required int accountId,
    required String occurredOn,
    String? dueOn,
    String? note,
  }) async {
    final person = _validateLoan(
      personName: personName,
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      dueOn: dueOn,
    );
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final current = await _readLoanRow(txn, id);
      final paid = await _paidTotal(txn, id);
      if (paid.count > 0 &&
          (current['kind'] != kind.code ||
              current['amount_minor'] != amountMinor ||
              current['account_id'] != accountId ||
              current['occurred_on'] != occurredOn)) {
        throw const InvalidLoanException(
          'This loan already has part payments, so its amount, '
          'account and date cannot be changed. Delete the payments '
          'first, then edit the loan.',
        );
      }
      // The account it already sits on may stay even if archived
      // since; moving to a different archived account is refused.
      final account = await _validateAccount(
        txn,
        accountId,
        keepAccountId: current['account_id'] as int,
      );
      final now = DateTime.now().toUtc().toIso8601String();
      await txn.update(
        'transactions',
        {
          'type': _principalType(kind).code,
          'amount_minor': amountMinor,
          'account_id': accountId,
          'occurred_on': occurredOn,
          'note': _principalNote(kind, person),
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [current['transaction_id']],
      );
      await txn.update(
        'loans',
        {
          'kind': kind.code,
          'person_name': person,
          'amount_minor': amountMinor,
          'currency_code': account.currencyCode,
          'account_id': accountId,
          'occurred_on': occurredOn,
          'due_on': dueOn,
          'note': _cleanNote(note),
          'updated_at': now,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Deletes a loan, its payments and every transaction they own,
  /// in one database transaction. The balances return exactly to
  /// what they would have been without the loan.
  Future<void> deleteLoan(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final current = await _readLoanRow(txn, id);
      final payments = await txn.query(
        'loan_payments',
        columns: ['transaction_id'],
        where: 'loan_id = ?',
        whereArgs: [id],
      );
      await txn.delete('loan_payments', where: 'loan_id = ?', whereArgs: [id]);
      for (final payment in payments) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [payment['transaction_id']],
        );
      }
      await txn.delete('loans', where: 'id = ?', whereArgs: [id]);
      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [current['transaction_id']],
      );
    });
  }

  /// Records one part payment and its balance transaction together.
  /// Refuses anything past the remaining amount.
  Future<void> addPayment({
    required int loanId,
    required int amountMinor,
    required int accountId,
    required String paidOn,
    String? note,
  }) async {
    if (amountMinor <= 0) {
      throw const InvalidLoanException(
        'The payment amount must be greater than zero.',
      );
    }
    _validateDate(paidOn, 'payment date');
    if (paidOn.compareTo(AppDates.today()) > 0) {
      throw const InvalidLoanException(
        'The payment date cannot be in the future.',
      );
    }
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final loan = await _readLoanRow(txn, loanId);
      if (paidOn.compareTo(loan['occurred_on'] as String) < 0) {
        throw const InvalidLoanException(
          'The payment date cannot be before the loan date.',
        );
      }
      final account = await _validateAccount(txn, accountId);
      if (account.currencyCode != loan['currency_code']) {
        throw InvalidLoanException(
          'This loan is in ${loan['currency_code']}, so the payment '
          'must use a ${loan['currency_code']} account. Mixing '
          'currencies would make the remaining amount wrong.',
        );
      }
      final paid = await _paidTotal(txn, loanId);
      final remaining = (loan['amount_minor'] as int) - paid.totalMinor;
      if (amountMinor > remaining) {
        throw InvalidLoanException(
          remaining <= 0
              ? 'This loan is already settled. No payment is due.'
              : 'That is more than the remaining '
                    '${Money.format(remaining, currency: loan['currency_code'] as String)}. '
                    'A payment can never pass the remaining amount.',
        );
      }
      final kind = LoanKind.fromCode(loan['kind'] as String);
      final transactionId = await _writeTransaction(
        txn,
        type: _paymentType(kind),
        amountMinor: amountMinor,
        accountId: accountId,
        occurredOn: paidOn,
        note: _paymentNote(kind, loan['person_name'] as String),
      );
      await txn.insert('loan_payments', {
        'loan_id': loanId,
        'amount_minor': amountMinor,
        'account_id': accountId,
        'transaction_id': transactionId,
        'paid_on': paidOn,
        'note': _cleanNote(note),
      });
    });
  }

  /// Deletes one payment and its transaction together, so the
  /// remaining amount grows back and the balance reverses exactly.
  Future<void> deletePayment(int paymentId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'loan_payments',
        columns: ['transaction_id'],
        where: 'id = ?',
        whereArgs: [paymentId],
      );
      if (rows.isEmpty) {
        throw const InvalidLoanException(
          'This payment no longer exists. Refresh and try again.',
        );
      }
      await txn.delete(
        'loan_payments',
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

  static TransactionType _principalType(LoanKind kind) =>
      kind == LoanKind.gave ? TransactionType.loanOut : TransactionType.loanIn;

  static TransactionType _paymentType(LoanKind kind) =>
      kind == LoanKind.gave ? TransactionType.loanIn : TransactionType.loanOut;

  static String _principalNote(LoanKind kind, String person) =>
      kind == LoanKind.gave
      ? 'Loan given to $person (Dena-Paona)'
      : 'Loan taken from $person (Dena-Paona)';

  static String _paymentNote(LoanKind kind, String person) =>
      kind == LoanKind.gave
      ? 'Loan repayment received from $person (Dena-Paona)'
      : 'Loan repayment paid to $person (Dena-Paona)';

  Future<int> _writeTransaction(
    Transaction txn, {
    required TransactionType type,
    required int amountMinor,
    required int accountId,
    required String occurredOn,
    required String note,
  }) {
    return txn.insert('transactions', {
      'type': type.code,
      'amount_minor': amountMinor,
      'account_id': accountId,
      'to_account_id': null,
      'category_id': null,
      'occurred_on': occurredOn,
      'note': note,
    });
  }

  Future<Map<String, Object?>> _readLoanRow(Transaction txn, int id) async {
    final rows = await txn.query('loans', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) {
      throw const InvalidLoanException(
        'This loan no longer exists. Refresh the list and try again.',
      );
    }
    return rows.first;
  }

  Future<({int totalMinor, int count})> _paidTotal(
    Transaction txn,
    int loanId,
  ) async {
    final rows = await txn.rawQuery(
      'SELECT COALESCE(SUM(amount_minor), 0) AS total, COUNT(*) AS c '
      'FROM loan_payments WHERE loan_id = ?',
      [loanId],
    );
    return (
      totalMinor: (rows.first['total'] as num).toInt(),
      count: (rows.first['c'] as num).toInt(),
    );
  }

  /// The account must exist and (unless it is the one already used)
  /// not be archived. Returns its currency.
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
      throw const InvalidLoanException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (rows.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidLoanException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
    return (currencyCode: rows.first['currency_code'] as String);
  }

  /// Checks the fields that need no database. Returns the cleaned
  /// person name.
  String _validateLoan({
    required String personName,
    required int amountMinor,
    required String occurredOn,
    required String? dueOn,
  }) {
    final person = personName.trim();
    if (person.isEmpty) {
      throw const InvalidLoanException('Please enter the person\'s name.');
    }
    if (amountMinor <= 0) {
      throw const InvalidLoanException('The amount must be greater than zero.');
    }
    _validateDate(occurredOn, 'loan date');
    if (occurredOn.compareTo(AppDates.today()) > 0) {
      throw const InvalidLoanException(
        'The loan date cannot be in the future.',
      );
    }
    if (dueOn != null) {
      _validateDate(dueOn, 'due date');
      if (dueOn.compareTo(occurredOn) < 0) {
        throw const InvalidLoanException(
          'The due date cannot be before the loan date.',
        );
      }
    }
    return person;
  }

  void _validateDate(String value, String label) {
    if (!AppDates.isValidDbDate(value)) {
      throw InvalidLoanException('Please choose a valid $label.');
    }
  }

  String? _cleanNote(String? note) {
    final clean = note?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
