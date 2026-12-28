import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/finance_transaction.dart';
import '../domain/transaction_type.dart';

class InvalidTransactionException implements Exception {
  const InvalidTransactionException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes transactions in SQLite.
class TransactionRepository {
  TransactionRepository(this._appDatabase);
  final AppDatabase _appDatabase;

  static const String _listSql = '''
SELECT t.id, t.type, t.amount_minor, t.occurred_on, t.note,
       t.account_id, t.to_account_id, t.category_id,
       a.name AS account_name, ta.name AS to_account_name,
       c.name AS category_name,
       COALESCE(l.id, lp.loan_id) AS loan_id,
       bp.bill_id AS bill_id,
       ss.id AS salary_slip_id
FROM transactions t
JOIN accounts a ON a.id = t.account_id
LEFT JOIN accounts ta ON ta.id = t.to_account_id
LEFT JOIN categories c ON c.id = t.category_id
LEFT JOIN loans l ON l.transaction_id = t.id
LEFT JOIN loan_payments lp ON lp.transaction_id = t.id
LEFT JOIN bill_payments bp ON bp.transaction_id = t.id
LEFT JOIN salary_slips ss ON ss.transaction_id = t.id
ORDER BY t.occurred_on DESC, t.id DESC
''';

  Future<List<FinanceTransaction>> getTransactions() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(_listSql);
    return rows
        .map(
          (row) => FinanceTransaction(
            id: row['id'] as int,
            type: TransactionType.fromCode(row['type'] as String),
            amountMinor: row['amount_minor'] as int,
            occurredOn: AppDates.fromDb(row['occurred_on'] as String),
            accountId: row['account_id'] as int,
            accountName: row['account_name'] as String,
            toAccountId: row['to_account_id'] as int?,
            toAccountName: row['to_account_name'] as String?,
            categoryId: row['category_id'] as int?,
            categoryName: row['category_name'] as String?,
            note: row['note'] as String?,
            loanId: row['loan_id'] as int?,
            billId: row['bill_id'] as int?,
            salarySlipId: row['salary_slip_id'] as int?,
          ),
        )
        .toList();
  }

  Future<void> add({
    required TransactionType type,
    required int amountMinor,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    required DateTime date,
    String? note,
  }) async {
    _validate(type, amountMinor, accountId, toAccountId, categoryId);
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await _validateCategory(txn, type, categoryId);
      await _validateAccounts(txn, accountId, toAccountId);
      await txn.insert('transactions', {
        'type': type.code,
        'amount_minor': amountMinor,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'category_id': categoryId,
        'occurred_on': AppDates.toDb(date),
        'note': _cleanNote(note),
      });
    });
  }

  Future<void> update({
    required int id,
    required TransactionType type,
    required int amountMinor,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    required DateTime date,
    String? note,
  }) async {
    _validate(type, amountMinor, accountId, toAccountId, categoryId);
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await _validateCategory(txn, type, categoryId);
      final current = await txn.query(
        'transactions',
        columns: ['account_id', 'to_account_id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (current.isEmpty) {
        throw const InvalidTransactionException(
          'This transaction no longer exists. Refresh the list and try again.',
        );
      }
      await _ensureNotLinkedTransaction(txn, id);
      // An old transaction may keep an account that was archived later,
      // but it cannot be moved TO an archived account.
      await _validateAccounts(
        txn,
        accountId,
        toAccountId,
        keepAccountIds: {
          current.first['account_id'] as int,
          if (current.first['to_account_id'] != null)
            current.first['to_account_id'] as int,
        },
      );
      final count = await txn.update(
        'transactions',
        {
          'type': type.code,
          'amount_minor': amountMinor,
          'account_id': accountId,
          'to_account_id': toAccountId,
          'category_id': categoryId,
          'occurred_on': AppDates.toDb(date),
          'note': _cleanNote(note),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidTransactionException(
          'This transaction no longer exists. Refresh the list and try again.',
        );
      }
    });
  }

  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await _ensureNotLinkedTransaction(txn, id);
      final count = await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidTransactionException(
          'This transaction no longer exists. Refresh the list and try again.',
        );
      }
    });
  }

  /// A transaction owned by a remittance (its expense), a work
  /// receipt (its income), a confirmed recurring month, a
  /// Dena-Paona loan/payment, a Cash milano reconciliation, a bill
  /// payment or a salary slip is edited and deleted from that
  /// screen, never on its own: changing it here would make the
  /// record and the account balance disagree.
  Future<void> _ensureNotLinkedTransaction(Transaction txn, int id) async {
    final remittance = await txn.query(
      'remittances',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (remittance.isNotEmpty) {
      throw const InvalidTransactionException(
        'This expense belongs to a remittance. '
        'Edit or delete it from Finance > Remittances.',
      );
    }
    final receipt = await txn.query(
      'work_receipts',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (receipt.isNotEmpty) {
      throw const InvalidTransactionException(
        'This income belongs to a work payment. '
        'Edit or delete it from Work.',
      );
    }
    final loan = await txn.query(
      'loans',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    final loanPayment = await txn.query(
      'loan_payments',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (loan.isNotEmpty || loanPayment.isNotEmpty) {
      throw const InvalidTransactionException(
        'This belongs to a Dena-Paona loan. '
        'Edit or delete it from Finance > Dena-Paona.',
      );
    }
    final cash = await txn.query(
      'cash_reconciliations',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (cash.isNotEmpty) {
      throw const InvalidTransactionException(
        'This is a Cash milano adjustment. '
        'Delete it from Finance > Cash milano, which reverses it.',
      );
    }
    final billPayment = await txn.query(
      'bill_payments',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (billPayment.isNotEmpty) {
      throw const InvalidTransactionException(
        'This expense belongs to a bill payment. '
        'Edit or delete it from Finance > Bill calendar.',
      );
    }
    final salarySlip = await txn.query(
      'salary_slips',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (salarySlip.isNotEmpty) {
      throw const InvalidTransactionException(
        'This income belongs to a salary slip. '
        'Edit or delete it from Work > Salary slips.',
      );
    }
    final recurring = await txn.query(
      'recurring_occurrences',
      columns: ['id'],
      where: 'transaction_id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (recurring.isNotEmpty) {
      throw const InvalidTransactionException(
        'This belongs to a confirmed recurring month (like salary '
        'or rent). Undo the confirmation from Finance > Recurring.',
      );
    }
  }

  void _validate(
    TransactionType type,
    int amountMinor,
    int accountId,
    int? toAccountId,
    int? categoryId,
  ) {
    if (type.isLoan) {
      // Loan movements are created only by the Dena-Paona screens,
      // together with their loan/payment record.
      throw const InvalidTransactionException(
        'Loan money is recorded from Finance > Dena-Paona.',
      );
    }
    if (type.isAdjustment) {
      // Adjustment movements are created only by Cash milano,
      // together with their reconciliation record and reason.
      throw const InvalidTransactionException(
        'Cash adjustments are recorded from Finance > Cash milano.',
      );
    }
    if (amountMinor <= 0) {
      throw const InvalidTransactionException(
        'The amount must be greater than zero.',
      );
    }
    if (accountId <= 0) {
      throw const InvalidTransactionException('Please choose an account.');
    }
    if (type == TransactionType.transfer) {
      if (toAccountId == null || toAccountId == accountId) {
        throw const InvalidTransactionException(
          'A transfer needs two different accounts.',
        );
      }
      if (categoryId != null) {
        throw const InvalidTransactionException(
          'A transfer cannot have a category.',
        );
      }
    } else {
      if (categoryId == null) {
        throw const InvalidTransactionException('Please choose a category.');
      }
      if (toAccountId != null) {
        throw const InvalidTransactionException(
          'Only a transfer has a destination account.',
        );
      }
    }
  }

  Future<void> _validateCategory(
    Transaction txn,
    TransactionType type,
    int? categoryId,
  ) async {
    if (categoryId == null) return;
    final rows = await txn.query(
      'categories',
      columns: ['kind'],
      where: 'id = ?',
      whereArgs: [categoryId],
    );
    if (rows.isEmpty || rows.first['kind'] != type.code) {
      throw InvalidTransactionException(
        'This category cannot be used for ${type.label.toLowerCase()}.',
      );
    }
  }

  /// Every account used must exist and (for new choices) not be archived.
  Future<void> _validateAccounts(
    Transaction txn,
    int accountId,
    int? toAccountId, {
    Set<int> keepAccountIds = const {},
  }) async {
    for (final id in [accountId, ?toAccountId]) {
      final rows = await txn.query(
        'accounts',
        columns: ['is_archived'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidTransactionException(
          'The chosen account no longer exists. Please choose another one.',
        );
      }
      if (rows.first['is_archived'] == 1 && !keepAccountIds.contains(id)) {
        throw const InvalidTransactionException(
          'The chosen account is archived. Please choose an active account.',
        );
      }
    }
  }

  String? _cleanNote(String? note) {
    final clean = note?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
