import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/budget_month.dart';
import '../domain/category_name.dart';
import '../domain/home_ledger.dart';

/// A barir hishab change that is not allowed. [message] is safe to show.
class InvalidHomeLedgerException implements Exception {
  const InvalidHomeLedgerException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes the home (BDT) book.
///
/// It writes ONLY home_entries / home_budgets. It never writes a
/// transaction and never touches accounts, so personal balances,
/// budgets and reports cannot change from anything here. The one
/// bridge is reading a remittance to mirror it as home income
/// (see home_ledger.dart for the link rules).
class HomeLedgerRepository {
  HomeLedgerRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<HomeLedgerOverview> getOverview() async {
    final db = await _appDatabase.database;
    final entryRows = await db.query(
      'home_entries',
      orderBy: 'occurred_on DESC, id DESC',
    );
    final budgetRows = await db.query(
      'home_budgets',
      orderBy: 'month DESC, category_code',
    );
    // Remittances not yet in the home book. The NOT EXISTS is
    // the same rule the UNIQUE link enforces on write.
    final candidateRows = await db.rawQuery('''
SELECT r.id, r.receiver_name, r.amount_received_minor, r.sent_on,
       r.received_on, r.status
FROM remittances r
WHERE NOT EXISTS (
  SELECT 1 FROM home_entries h WHERE h.remittance_id = r.id
)
ORDER BY r.sent_on DESC, r.id DESC
''');
    return HomeLedgerOverview(
      entries: entryRows.map(_entryFromRow).toList(),
      budgets: budgetRows.map(_budgetFromRow).toList(),
      unlinkedRemittances: candidateRows.map(_candidateFromRow).toList(),
    );
  }

  HomeEntry _entryFromRow(Map<String, Object?> row) {
    return HomeEntry(
      id: row['id'] as int,
      kind: HomeEntryKind.fromCode(row['kind'] as String),
      categoryCode: row['category_code'] as String,
      memberName: row['member_name'] as String,
      amountMinor: row['amount_minor'] as int,
      occurredOn: row['occurred_on'] as String,
      note: row['note'] as String?,
      remittanceId: row['remittance_id'] as int?,
    );
  }

  HomeBudget _budgetFromRow(Map<String, Object?> row) {
    return HomeBudget(
      id: row['id'] as int,
      categoryCode: row['category_code'] as String,
      month: row['month'] as String,
      amountMinor: row['amount_minor'] as int,
    );
  }

  HomeRemittanceCandidate _candidateFromRow(Map<String, Object?> row) {
    return HomeRemittanceCandidate(
      remittanceId: row['id'] as int,
      receiverName: row['receiver_name'] as String,
      amountReceivedMinor: row['amount_received_minor'] as int,
      sentOn: row['sent_on'] as String,
      receivedOn: row['received_on'] as String?,
      isReceived: row['status'] == 'received',
    );
  }

  HomeEntryInput _checked({
    required HomeEntryKind kind,
    required String categoryCode,
    required String memberName,
    required int amountMinor,
    required String occurredOn,
    String? note,
  }) {
    try {
      return HomeEntryInput.checked(
        kind: kind,
        categoryCode: categoryCode,
        memberName: memberName,
        amountMinor: amountMinor,
        occurredOn: occurredOn,
        note: note,
        today: AppDates.today(),
      );
    } on ArgumentError catch (error) {
      throw InvalidHomeLedgerException('${error.message}');
    }
  }

  Map<String, Object?> _entryValues(HomeEntryInput input) {
    return {
      'kind': input.kind.code,
      'category_code': input.categoryCode,
      'member_name': input.memberName,
      'amount_minor': input.amountMinor,
      'occurred_on': input.occurredOn,
      'note': input.note,
    };
  }

  /// Adds a manual entry. Manual entries never carry a
  /// remittance link; that only happens through
  /// [addFromRemittance].
  Future<void> addEntry({
    required HomeEntryKind kind,
    required String categoryCode,
    required String memberName,
    required int amountMinor,
    required String occurredOn,
    String? note,
  }) async {
    final input = _checked(
      kind: kind,
      categoryCode: categoryCode,
      memberName: memberName,
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      note: note,
    );
    final db = await _appDatabase.database;
    await db.insert('home_entries', _entryValues(input));
  }

  /// Edits an entry. A remittance-linked entry mirrors its
  /// remittance, so here only its note may change; trying to
  /// change amount/date/member/kind/category is refused with
  /// directions to edit the remittance instead (which syncs
  /// this entry in the same transaction).
  Future<void> updateEntry({
    required int id,
    required HomeEntryKind kind,
    required String categoryCode,
    required String memberName,
    required int amountMinor,
    required String occurredOn,
    String? note,
  }) async {
    final input = _checked(
      kind: kind,
      categoryCode: categoryCode,
      memberName: memberName,
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      note: note,
    );
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'home_entries',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (rows.isEmpty) {
        throw const InvalidHomeLedgerException(
          'This entry no longer exists. Refresh the list and try again.',
        );
      }
      final current = _entryFromRow(rows.first);
      if (current.isRemittanceLinked) {
        final mirrorTouched =
            current.kind != input.kind ||
            current.categoryCode != input.categoryCode ||
            current.memberName != input.memberName ||
            current.amountMinor != input.amountMinor ||
            current.occurredOn != input.occurredOn;
        if (mirrorTouched) {
          throw const InvalidHomeLedgerException(
            'This entry comes from a remittance, so its amount, '
            'date and member follow the remittance. Edit the '
            'remittance to correct them, or remove this entry '
            'from Barir hishab first. Only the note can change here.',
          );
        }
        await txn.update(
          'home_entries',
          {
            'note': input.note,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        return;
      }
      await txn.update(
        'home_entries',
        {
          ..._entryValues(input),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  /// Deletes an entry. For a remittance-linked entry this only
  /// removes/unlinks the home entry — the remittance and its
  /// personal expense stay exactly as they are, and the
  /// remittance can be added again later.
  Future<void> deleteEntry(int id) async {
    final db = await _appDatabase.database;
    final count = await db.delete(
      'home_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidHomeLedgerException(
        'This entry no longer exists. Refresh the list and try again.',
      );
    }
  }

  /// Adds a remittance's received BDT amount once as home
  /// income. The remittance row is re-read inside the
  /// transaction and the link re-checked, so a stale picker or
  /// a double tap can never add the same money twice (the
  /// UNIQUE link is the final guard).
  Future<void> addFromRemittance(int remittanceId, {String? note}) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'remittances',
        columns: [
          'receiver_name',
          'amount_received_minor',
          'sent_on',
          'received_on',
          'status',
        ],
        where: 'id = ?',
        whereArgs: [remittanceId],
      );
      if (rows.isEmpty) {
        throw const InvalidHomeLedgerException(
          'This remittance no longer exists. Refresh the list and try again.',
        );
      }
      final linked = await txn.query(
        'home_entries',
        columns: ['id'],
        where: 'remittance_id = ?',
        whereArgs: [remittanceId],
      );
      if (linked.isNotEmpty) {
        throw const InvalidHomeLedgerException(
          'This remittance is already in Barir hishab. '
          'The same money is never added twice.',
        );
      }
      final row = rows.first;
      final candidate = HomeRemittanceCandidate(
        remittanceId: remittanceId,
        receiverName: row['receiver_name'] as String,
        amountReceivedMinor: row['amount_received_minor'] as int,
        sentOn: row['sent_on'] as String,
        receivedOn: row['received_on'] as String?,
        isReceived: row['status'] == 'received',
      );
      final refusal = HomeRemittanceLink.refusalReason(
        candidate,
        AppDates.today(),
      );
      if (refusal != null) {
        throw InvalidHomeLedgerException(refusal);
      }
      final cleanNote = note?.trim();
      try {
        await txn.insert('home_entries', {
          'kind': HomeEntryKind.income.code,
          'category_code': 'remittance',
          'member_name': CategoryName.clean(candidate.receiverName),
          'amount_minor': candidate.amountReceivedMinor,
          'occurred_on': candidate.entryDate,
          'note': (cleanNote == null || cleanNote.isEmpty) ? null : cleanNote,
          'remittance_id': remittanceId,
        });
      } on DatabaseException {
        // UNIQUE(remittance_id) fired despite the re-check above
        // (two writes racing). Same friendly answer.
        throw const InvalidHomeLedgerException(
          'This remittance is already in Barir hishab. '
          'The same money is never added twice.',
        );
      }
    });
  }

  /// Sets (or replaces) one category's budget for one month.
  Future<void> setBudget({
    required String categoryCode,
    required BudgetMonth month,
    required int amountMinor,
  }) async {
    if (!HomeCategory.isValidFor(categoryCode, HomeEntryKind.expense)) {
      throw const InvalidHomeLedgerException(
        'Budgets are for expense categories. Please choose one.',
      );
    }
    if (amountMinor <= 0) {
      throw const InvalidHomeLedgerException(
        'The budget must be greater than zero. '
        'Remove the budget instead of setting it to zero.',
      );
    }
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final existing = await txn.query(
        'home_budgets',
        columns: ['id'],
        where: 'category_code = ? AND month = ?',
        whereArgs: [categoryCode, month.key],
      );
      if (existing.isEmpty) {
        await txn.insert('home_budgets', {
          'category_code': categoryCode,
          'month': month.key,
          'amount_minor': amountMinor,
        });
      } else {
        await txn.update(
          'home_budgets',
          {
            'amount_minor': amountMinor,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
      }
    });
  }

  Future<void> deleteBudget({
    required String categoryCode,
    required BudgetMonth month,
  }) async {
    final db = await _appDatabase.database;
    await db.delete(
      'home_budgets',
      where: 'category_code = ? AND month = ?',
      whereArgs: [categoryCode, month.key],
    );
  }

  /// Copies the previous month's budgets into [month], replacing
  /// any budgets already set for [month] in those categories.
  /// Returns how many budget lines were copied (0 when the
  /// previous month had none).
  Future<int> copyPreviousMonthBudgets(BudgetMonth month) async {
    final previous = month.previous;
    if (previous == null) return 0;
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final rows = await txn.query(
        'home_budgets',
        where: 'month = ?',
        whereArgs: [previous.key],
      );
      for (final row in rows) {
        final categoryCode = row['category_code'] as String;
        final existing = await txn.query(
          'home_budgets',
          columns: ['id'],
          where: 'category_code = ? AND month = ?',
          whereArgs: [categoryCode, month.key],
        );
        if (existing.isEmpty) {
          await txn.insert('home_budgets', {
            'category_code': categoryCode,
            'month': month.key,
            'amount_minor': row['amount_minor'],
          });
        } else {
          await txn.update(
            'home_budgets',
            {
              'amount_minor': row['amount_minor'],
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            },
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        }
      }
      return rows.length;
    });
  }
}
