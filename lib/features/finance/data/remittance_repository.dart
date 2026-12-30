import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/category_name.dart';
import '../domain/remittance.dart';

/// A remittance change that is not allowed. [message] is safe to show.
class InvalidRemittanceException implements Exception {
  const InvalidRemittanceException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes remittances in SQLite.
///
/// Accounting: every remittance owns ONE expense transaction
/// (amount sent + fee, category "Remittance", from the source account,
/// dated the sent date). Add, edit and delete always change both rows
/// in ONE database transaction, so the remittance record and the
/// account balance can never disagree.
///
/// Barir hishab link: when this remittance was added to the
/// home (BDT) book, that home entry mirrors amount received,
/// receiver and entry date (received, else sent). Editing the
/// remittance — or marking it received/sent — updates the home
/// entry in the SAME transaction, so the home book can never
/// silently drift from the remittance (backup restore refuses
/// a mismatch). The one edit refused while linked is moving
/// the entry date into the future: home money has already
/// moved. Remove the entry from Barir hishab first, then edit.
class RemittanceRepository {
  RemittanceRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  /// The expense category every remittance transaction belongs to.
  /// Created on first use; unarchived if it was archived.
  static const String categoryName = 'Remittance';

  static const String _listSql = '''
SELECT r.id, r.receiver_name, r.amount_sent_minor, r.fee_minor,
       r.exchange_rate_micro, r.amount_received_minor, r.method, r.status,
       r.sent_on, r.received_on, r.reference, r.note,
       r.account_id, r.transaction_id, a.name AS account_name
FROM remittances r
JOIN accounts a ON a.id = r.account_id
ORDER BY r.sent_on DESC, r.id DESC
''';

  /// All remittances, newest sent first.
  Future<List<Remittance>> getRemittances() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(_listSql);
    return rows.map(_fromRow).toList();
  }

  /// Names sent to before, most recent first, for form suggestions.
  Future<List<String>> getPastReceivers() async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery('''
SELECT receiver_name, MAX(sent_on) AS last_sent
FROM remittances
GROUP BY receiver_name COLLATE NOCASE
ORDER BY last_sent DESC, receiver_name
''');
    return rows.map((row) => row['receiver_name'] as String).toList();
  }

  Remittance _fromRow(Map<String, Object?> row) {
    return Remittance(
      id: row['id'] as int,
      receiverName: row['receiver_name'] as String,
      amountSentMinor: row['amount_sent_minor'] as int,
      feeMinor: row['fee_minor'] as int,
      exchangeRateMicro: row['exchange_rate_micro'] as int,
      amountReceivedMinor: row['amount_received_minor'] as int,
      method: RemittanceMethod.fromCode(row['method'] as String),
      status: RemittanceStatus.fromCode(row['status'] as String),
      sentOn: row['sent_on'] as String,
      receivedOn: row['received_on'] as String?,
      reference: row['reference'] as String?,
      note: row['note'] as String?,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String,
      transactionId: row['transaction_id'] as int?,
    );
  }

  /// Adds a remittance and its expense transaction together.
  Future<void> add({
    required String receiverName,
    required int amountSentMinor,
    required int feeMinor,
    required int exchangeRateMicro,
    required int amountReceivedMinor,
    required RemittanceMethod method,
    required RemittanceStatus status,
    required String sentOn,
    String? receivedOn,
    String? reference,
    String? note,
    required int accountId,
  }) async {
    final clean = _validate(
      receiverName: receiverName,
      amountSentMinor: amountSentMinor,
      feeMinor: feeMinor,
      exchangeRateMicro: exchangeRateMicro,
      amountReceivedMinor: amountReceivedMinor,
      status: status,
      sentOn: sentOn,
      receivedOn: receivedOn,
      accountId: accountId,
    );
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await _validateAccount(txn, accountId);
      final transactionId = await _writeExpenseTransaction(
        txn,
        receiverName: clean.receiver,
        totalOutMinor: amountSentMinor + feeMinor,
        accountId: accountId,
        sentOn: sentOn,
        note: note,
      );
      await txn.insert('remittances', {
        'receiver_name': clean.receiver,
        'amount_sent_minor': amountSentMinor,
        'fee_minor': feeMinor,
        'exchange_rate_micro': exchangeRateMicro,
        'amount_received_minor': amountReceivedMinor,
        'method': method.code,
        'status': status.code,
        'sent_on': sentOn,
        'received_on': clean.receivedOn,
        'reference': _cleanText(reference),
        'note': _cleanText(note),
        'account_id': accountId,
        'transaction_id': transactionId,
      });
    });
  }

  /// Edits a remittance and its expense transaction together.
  ///
  /// The source account may stay the same even if it was archived later
  /// (like editing an old transaction), but it cannot be changed TO an
  /// archived account.
  Future<void> update({
    required int id,
    required String receiverName,
    required int amountSentMinor,
    required int feeMinor,
    required int exchangeRateMicro,
    required int amountReceivedMinor,
    required RemittanceMethod method,
    required RemittanceStatus status,
    required String sentOn,
    String? receivedOn,
    String? reference,
    String? note,
    required int accountId,
  }) async {
    final clean = _validate(
      receiverName: receiverName,
      amountSentMinor: amountSentMinor,
      feeMinor: feeMinor,
      exchangeRateMicro: exchangeRateMicro,
      amountReceivedMinor: amountReceivedMinor,
      status: status,
      sentOn: sentOn,
      receivedOn: receivedOn,
      accountId: accountId,
    );
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final current = await txn.query(
        'remittances',
        columns: ['account_id', 'transaction_id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (current.isEmpty) {
        throw const InvalidRemittanceException(
          'This remittance no longer exists. Refresh the list and try again.',
        );
      }
      await _validateAccount(
        txn,
        accountId,
        keepAccountId: current.first['account_id'] as int,
      );
      final transactionId = await _writeExpenseTransaction(
        txn,
        existingTransactionId: current.first['transaction_id'] as int?,
        receiverName: clean.receiver,
        totalOutMinor: amountSentMinor + feeMinor,
        accountId: accountId,
        sentOn: sentOn,
        note: note,
      );
      final count = await txn.update(
        'remittances',
        {
          'receiver_name': clean.receiver,
          'amount_sent_minor': amountSentMinor,
          'fee_minor': feeMinor,
          'exchange_rate_micro': exchangeRateMicro,
          'amount_received_minor': amountReceivedMinor,
          'method': method.code,
          'status': status.code,
          'sent_on': sentOn,
          'received_on': clean.receivedOn,
          'reference': _cleanText(reference),
          'note': _cleanText(note),
          'account_id': accountId,
          'transaction_id': transactionId,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidRemittanceException(
          'This remittance no longer exists. Refresh the list and try again.',
        );
      }
      // Keep a linked barir hishab entry mirroring this
      // remittance (amount / receiver / date), same transaction.
      await _syncLinkedHomeEntry(
        txn,
        remittanceId: id,
        amountReceivedMinor: amountReceivedMinor,
        receiverName: clean.receiver,
        entryDate: clean.receivedOn ?? sentOn,
      );
    });
  }

  /// Marks a remittance received (with the received date), or back to
  /// sent (clearing the received date). The expense transaction does not
  /// change: the money left the account on the sent date either way.
  Future<void> setStatus(
    int id,
    RemittanceStatus status, {
    String? receivedOn,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'remittances',
        columns: ['sent_on', 'receiver_name', 'amount_received_minor'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidRemittanceException(
          'This remittance no longer exists. Refresh the list and try again.',
        );
      }
      String? cleanReceivedOn;
      if (status == RemittanceStatus.received) {
        cleanReceivedOn = receivedOn ?? AppDates.today();
        if (!AppDates.isValidDbDate(cleanReceivedOn)) {
          throw const InvalidRemittanceException(
            'The received date is not a real date.',
          );
        }
        if (cleanReceivedOn.compareTo(rows.first['sent_on'] as String) < 0) {
          throw const InvalidRemittanceException(
            'The received date cannot be before the sent date.',
          );
        }
      }
      await txn.update(
        'remittances',
        {
          'status': status.code,
          'received_on': cleanReceivedOn,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      // The home entry's date is received (else sent), so a
      // status change moves it too — same transaction.
      await _syncLinkedHomeEntry(
        txn,
        remittanceId: id,
        amountReceivedMinor: rows.first['amount_received_minor'] as int,
        receiverName: rows.first['receiver_name'] as String,
        entryDate: cleanReceivedOn ?? (rows.first['sent_on'] as String),
      );
    });
  }

  /// Updates the barir hishab entry linked to this remittance,
  /// if any, so it keeps mirroring amount received, receiver
  /// and entry date. A future entry date is refused while
  /// linked (home money has already moved); the whole edit
  /// rolls back, so nothing is left half-changed.
  Future<void> _syncLinkedHomeEntry(
    Transaction txn, {
    required int remittanceId,
    required int amountReceivedMinor,
    required String receiverName,
    required String entryDate,
  }) async {
    final linked = await txn.query(
      'home_entries',
      columns: ['id'],
      where: 'remittance_id = ?',
      whereArgs: [remittanceId],
    );
    if (linked.isEmpty) return;
    if (entryDate.compareTo(AppDates.today()) > 0) {
      throw const InvalidRemittanceException(
        'This remittance is in Barir hishab, and home entries '
        'cannot be dated in the future. Remove it from Barir '
        'hishab first, or choose a date up to today.',
      );
    }
    await txn.update(
      'home_entries',
      {
        'amount_minor': amountReceivedMinor,
        'member_name': CategoryName.clean(receiverName),
        'occurred_on': entryDate,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'remittance_id = ?',
      whereArgs: [remittanceId],
    );
  }

  /// Deletes a remittance AND its expense transaction, in one
  /// transaction, so the money comes back into the account balance.
  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'remittances',
        columns: ['transaction_id'],
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidRemittanceException(
          'This remittance no longer exists. Refresh the list and try again.',
        );
      }
      // A barir hishab entry linked to this remittance goes first
      // (it points at the remittance), then the remittance: it
      // links to the transaction, and the link is ON DELETE
      // RESTRICT, so the transaction cannot go first.
      await txn.delete(
        'home_entries',
        where: 'remittance_id = ?',
        whereArgs: [id],
      );
      await txn.delete('remittances', where: 'id = ?', whereArgs: [id]);
      final transactionId = rows.first['transaction_id'] as int?;
      if (transactionId != null) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [transactionId],
        );
      }
    });
  }

  /// Creates or updates the linked expense transaction and returns its id.
  /// If the old transaction is missing (for example a restored backup
  /// without it), a fresh one is created so the link is whole again.
  Future<int> _writeExpenseTransaction(
    Transaction txn, {
    int? existingTransactionId,
    required String receiverName,
    required int totalOutMinor,
    required int accountId,
    required String sentOn,
    String? note,
  }) async {
    final categoryId = await _ensureRemittanceCategory(txn);
    final cleanNote = _cleanText(note);
    final values = {
      'type': 'expense',
      'amount_minor': totalOutMinor,
      'account_id': accountId,
      'to_account_id': null,
      'category_id': categoryId,
      'occurred_on': sentOn,
      'note': cleanNote == null
          ? 'Remittance to $receiverName'
          : 'Remittance to $receiverName — $cleanNote',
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

  /// The "Remittance" expense category id, creating it if missing and
  /// unarchiving it if it was archived (a new remittance must be visible
  /// in reports under a live category).
  Future<int> _ensureRemittanceCategory(Transaction txn) async {
    final rows = await txn.query(
      'categories',
      columns: ['id', 'name', 'is_archived'],
      where: 'kind = ?',
      whereArgs: ['expense'],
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
      ['expense'],
    );
    return txn.insert('categories', {
      'name': categoryName,
      'kind': 'expense',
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
      throw const InvalidRemittanceException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (rows.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidRemittanceException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
  }

  /// Checks every field and returns the cleaned receiver name and the
  /// received date to store. A received remittance without a received
  /// date is stored as received today; a sent one stores no date.
  ({String receiver, String? receivedOn}) _validate({
    required String receiverName,
    required int amountSentMinor,
    required int feeMinor,
    required int exchangeRateMicro,
    required int amountReceivedMinor,
    required RemittanceStatus status,
    required String sentOn,
    required String? receivedOn,
    required int accountId,
  }) {
    final receiver = CategoryName.clean(receiverName);
    if (receiver.isEmpty) {
      throw const InvalidRemittanceException('Enter who you sent it to.');
    }
    if (amountSentMinor <= 0) {
      throw const InvalidRemittanceException(
        'The amount sent must be greater than zero.',
      );
    }
    if (feeMinor < 0) {
      throw const InvalidRemittanceException('The fee cannot be negative.');
    }
    if (exchangeRateMicro <= 0) {
      throw const InvalidRemittanceException(
        'The exchange rate must be greater than zero.',
      );
    }
    if (amountReceivedMinor <= 0) {
      throw const InvalidRemittanceException(
        'The amount received must be greater than zero.',
      );
    }
    if (accountId <= 0) {
      throw const InvalidRemittanceException('Please choose an account.');
    }
    if (!AppDates.isValidDbDate(sentOn)) {
      throw const InvalidRemittanceException(
        'The sent date is not a real date.',
      );
    }
    String? cleanReceivedOn;
    if (status == RemittanceStatus.received) {
      cleanReceivedOn = receivedOn ?? AppDates.today();
      if (!AppDates.isValidDbDate(cleanReceivedOn)) {
        throw const InvalidRemittanceException(
          'The received date is not a real date.',
        );
      }
      if (cleanReceivedOn.compareTo(sentOn) < 0) {
        throw const InvalidRemittanceException(
          'The received date cannot be before the sent date.',
        );
      }
    }
    return (receiver: receiver, receivedOn: cleanReceivedOn);
  }

  String? _cleanText(String? text) {
    final clean = text?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
