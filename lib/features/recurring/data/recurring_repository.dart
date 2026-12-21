import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../finance/domain/transaction_type.dart';
import '../domain/recurring.dart';

/// A recurring change that is not allowed. [message] is safe to show.
class InvalidRecurringException implements Exception {
  const InvalidRecurringException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The only place that reads and writes recurring rules and months.
///
/// ASK FIRST: a pending month posts NOTHING. Only [confirm] creates a
/// transaction — exactly one, in the same database transaction that
/// marks the month confirmed — with the real amount and real date he
/// entered. Salary is flexible (amount and day may be unknown); rent
/// is fixed (day 10, reminded before). Deleting a rule keeps its
/// confirmed transactions (they become ordinary transactions) and
/// removes its months, pending ones included.
class RecurringRepository {
  RecurringRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _ruleSql = '''
SELECT r.*, a.name AS account_name, c.name AS category_name
FROM recurring_rules r
JOIN accounts a ON a.id = r.account_id
JOIN categories c ON c.id = r.category_id
ORDER BY r.is_active DESC, r.kind DESC, r.title COLLATE NOCASE, r.id
''';

  /// Rules, still-pending months and this month's status per rule.
  ///
  /// Reading first CREATES this month's pending occurrence for every
  /// active rule that does not have one yet (idempotent: the
  /// UNIQUE(rule_id, period) rule plus the existence check mean
  /// opening the app ten times asks once). Missed past months are
  /// never back-filled; a past month that is still pending stays
  /// visible as overdue until confirmed or skipped.
  Future<RecurringOverview> getOverview({String? today}) async {
    final day = today ?? AppDates.today();
    await ensureCurrentOccurrences(today: day);
    final db = await _appDatabase.database;
    final period = RecurringMath.periodOf(day);
    final rules = (await db.rawQuery(_ruleSql)).map(_ruleFromRow).toList();
    final ruleById = {for (final rule in rules) rule.id: rule};

    final pendingRows = await db.rawQuery('''
SELECT o.* FROM recurring_occurrences o
JOIN recurring_rules r ON r.id = o.rule_id
WHERE o.status = 'pending' AND r.is_active = 1
ORDER BY o.period, r.title COLLATE NOCASE, o.id
''');
    final pending = [
      for (final row in pendingRows)
        if (ruleById[row['rule_id'] as int] != null)
          RecurringItem(
            rule: ruleById[row['rule_id'] as int]!,
            occurrence: _occurrenceFromRow(row),
          ),
    ];

    final currentRows = await db.rawQuery(
      '''
SELECT o.*, t.amount_minor AS confirmed_amount_minor,
       t.occurred_on AS confirmed_on, a.name AS confirmed_account_name
FROM recurring_occurrences o
LEFT JOIN transactions t ON t.id = o.transaction_id
LEFT JOIN accounts a ON a.id = t.account_id
WHERE o.period = ?
''',
      [period],
    );
    return RecurringOverview(
      rules: rules,
      pending: pending,
      currentByRuleId: {
        for (final row in currentRows)
          row['rule_id'] as int: _occurrenceFromRow(row),
      },
      today: day,
    );
  }

  /// Creates this month's pending occurrence for each active rule
  /// that lacks one. Safe to call on every app open.
  Future<void> ensureCurrentOccurrences({String? today}) async {
    final day = today ?? AppDates.today();
    final period = RecurringMath.periodOf(day);
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rules = (await txn.rawQuery(_ruleSql)).map(_ruleFromRow).toList();
      final existing = await txn.query(
        'recurring_occurrences',
        columns: ['rule_id'],
        where: 'period = ?',
        whereArgs: [period],
      );
      final needing = RecurringMath.ruleIdsNeedingCurrentOccurrence(
        rules: rules,
        ruleIdsWithCurrentOccurrence: {
          for (final row in existing) row['rule_id'] as int,
        },
      );
      for (final ruleId in needing) {
        // OR IGNORE is the belt to the check's braces: even if two
        // reads race, UNIQUE(rule_id, period) allows only one row.
        await txn.insert('recurring_occurrences', {
          'rule_id': ruleId,
          'period': period,
          'status': 'pending',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  Future<List<RecurringRule>> getRules() async {
    final db = await _appDatabase.database;
    return (await db.rawQuery(_ruleSql)).map(_ruleFromRow).toList();
  }

  /// Adds a rule and, when active, this month's pending occurrence,
  /// so a salary rule made on the 21st asks about this month at once
  /// (he can skip it if this month already came and went).
  Future<int> addRule({
    required TransactionType kind,
    required String title,
    int? amountMinor,
    required int accountId,
    required int categoryId,
    int? dayOfMonth,
    int remindDaysBefore = 3,
    bool isActive = true,
    String? note,
    String? today,
  }) async {
    final cleanTitle = _validate(
      kind: kind,
      title: title,
      amountMinor: amountMinor,
      dayOfMonth: dayOfMonth,
      remindDaysBefore: remindDaysBefore,
    );
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      await _validateAccountAndCategory(txn, kind, accountId, categoryId);
      final id = await txn.insert('recurring_rules', {
        'kind': kind.code,
        'title': cleanTitle,
        'amount_minor': amountMinor,
        'account_id': accountId,
        'category_id': categoryId,
        'day_of_month': dayOfMonth,
        'remind_days_before': remindDaysBefore,
        'is_active': isActive ? 1 : 0,
        'note': _cleanText(note),
      });
      if (isActive) {
        await txn.insert('recurring_occurrences', {
          'rule_id': id,
          'period': RecurringMath.periodOf(today ?? AppDates.today()),
          'status': 'pending',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      return id;
    });
  }

  /// Edits a rule. The kind can never change (a salary rule stays
  /// income; delete and re-add to change it), so a confirmed month's
  /// transaction always matches its rule. Past transactions are not
  /// touched. Resuming a paused rule creates this month's pending
  /// occurrence when it does not exist yet.
  Future<void> updateRule({
    required int id,
    required String title,
    int? amountMinor,
    required int accountId,
    required int categoryId,
    int? dayOfMonth,
    int remindDaysBefore = 3,
    required bool isActive,
    String? note,
    String? today,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final current = await txn.query(
        'recurring_rules',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (current.isEmpty) {
        throw const InvalidRecurringException(
          'This recurring rule no longer exists. Refresh and try again.',
        );
      }
      final kind = TransactionType.fromCode(current.first['kind'] as String);
      final cleanTitle = _validate(
        kind: kind,
        title: title,
        amountMinor: amountMinor,
        dayOfMonth: dayOfMonth,
        remindDaysBefore: remindDaysBefore,
      );
      await _validateAccountAndCategory(
        txn,
        kind,
        accountId,
        categoryId,
        keepAccountId: current.first['account_id'] as int,
      );
      await txn.update(
        'recurring_rules',
        {
          'title': cleanTitle,
          'amount_minor': amountMinor,
          'account_id': accountId,
          'category_id': categoryId,
          'day_of_month': dayOfMonth,
          'remind_days_before': remindDaysBefore,
          'is_active': isActive ? 1 : 0,
          'note': _cleanText(note),
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (isActive) {
        await txn.insert('recurring_occurrences', {
          'rule_id': id,
          'period': RecurringMath.periodOf(today ?? AppDates.today()),
          'status': 'pending',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// Pauses or resumes a rule. Pausing asks nothing (pending months
  /// are kept but hidden); resuming creates this month's pending
  /// occurrence when missing.
  Future<void> setActive(int id, bool isActive, {String? today}) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final count = await txn.update(
        'recurring_rules',
        {
          'is_active': isActive ? 1 : 0,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidRecurringException(
          'This recurring rule no longer exists. Refresh and try again.',
        );
      }
      if (isActive) {
        await txn.insert('recurring_occurrences', {
          'rule_id': id,
          'period': RecurringMath.periodOf(today ?? AppDates.today()),
          'status': 'pending',
        }, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
  }

  /// Deletes a rule and all its months (pending included). Confirmed
  /// transactions are KEPT as ordinary transactions: money that
  /// really moved must never vanish because a rule was removed.
  Future<void> deleteRule(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await txn.delete(
        'recurring_occurrences',
        where: 'rule_id = ?',
        whereArgs: [id],
      );
      final count = await txn.delete(
        'recurring_rules',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidRecurringException(
          'This recurring rule no longer exists. Refresh and try again.',
        );
      }
    });
  }

  /// Confirms a pending month with the REAL amount and date and posts
  /// exactly one transaction into [accountId], atomically. Confirming
  /// an already confirmed/skipped month is refused, so a double tap
  /// can never post twice.
  Future<void> confirm({
    required int occurrenceId,
    required int amountMinor,
    required String occurredOn,
    required int accountId,
  }) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final item = await _itemIn(txn, occurrenceId);
      if (!RecurringMath.canConfirm(item.occurrence.status)) {
        throw InvalidRecurringException(
          item.occurrence.status == OccurrenceStatus.confirmed
              ? 'This month is already confirmed. It was not posted again.'
              : 'This month was skipped. Undo the skip first if it '
                    'should be confirmed.',
        );
      }
      final draft = _draft(item.rule, amountMinor, occurredOn);
      await _validateAccountAndCategory(
        txn,
        item.rule.kind,
        accountId,
        item.rule.categoryId,
        categoryMayBeArchived: true,
      );
      final transactionId = await txn.insert('transactions', {
        'type': draft.type.code,
        'amount_minor': draft.amountMinor,
        'account_id': accountId,
        'to_account_id': null,
        'category_id': item.rule.categoryId,
        'occurred_on': draft.occurredOn,
        'note': draft.note,
      });
      final count = await txn.update(
        'recurring_occurrences',
        {
          'status': 'confirmed',
          'transaction_id': transactionId,
          'snoozed_until': null,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: "id = ? AND status = 'pending'",
        whereArgs: [occurrenceId],
      );
      if (count == 0) {
        // Someone confirmed it first; throwing rolls the insert back.
        throw const InvalidRecurringException(
          'This month is already confirmed. It was not posted again.',
        );
      }
    });
  }

  /// "Not this month." Posts nothing; the month stops asking.
  Future<void> skip(int occurrenceId) =>
      _transition(occurrenceId, from: OccurrenceStatus.pending, to: 'skipped');

  /// Undoes a skip: the month asks again.
  Future<void> unskip(int occurrenceId) =>
      _transition(occurrenceId, from: OccurrenceStatus.skipped, to: 'pending');

  /// "Remind me later": snoozes a pending month for [days] days.
  Future<void> snooze(int occurrenceId, {int days = 3, String? today}) async {
    if (days < 1 || days > 31) {
      throw const InvalidRecurringException('Snooze by 1 to 31 days.');
    }
    final until = AppDates.addDays(today ?? AppDates.today(), days);
    final db = await _appDatabase.database;
    final count = await db.update(
      'recurring_occurrences',
      {
        'snoozed_until': until,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: "id = ? AND status = 'pending'",
      whereArgs: [occurrenceId],
    );
    if (count == 0) {
      throw const InvalidRecurringException(
        'Only a pending month can be snoozed. Refresh and try again.',
      );
    }
  }

  /// Undoes a confirmation from Recurring (the Transactions screen
  /// refuses to edit/delete a recurring transaction and points here):
  /// the posted transaction is deleted and the month asks again, in
  /// one database transaction.
  Future<void> undoConfirmation(int occurrenceId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final item = await _itemIn(txn, occurrenceId);
      if (!RecurringMath.canUndoConfirmation(item.occurrence.status) ||
          item.occurrence.transactionId == null) {
        throw const InvalidRecurringException(
          'Only a confirmed month can be undone. Refresh and try again.',
        );
      }
      await txn.update(
        'recurring_occurrences',
        {
          'status': 'pending',
          'transaction_id': null,
          'snoozed_until': null,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [occurrenceId],
      );
      await txn.delete(
        'transactions',
        where: 'id = ?',
        whereArgs: [item.occurrence.transactionId],
      );
    });
  }

  Future<void> _transition(
    int occurrenceId, {
    required OccurrenceStatus from,
    required String to,
  }) async {
    final db = await _appDatabase.database;
    final count = await db.update(
      'recurring_occurrences',
      {
        'status': to,
        'transaction_id': null,
        'snoozed_until': null,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ? AND status = ?',
      whereArgs: [occurrenceId, from.code],
    );
    if (count == 0) {
      throw const InvalidRecurringException(
        'This month changed already. Refresh and try again.',
      );
    }
  }

  Future<RecurringItem> _itemIn(Transaction txn, int occurrenceId) async {
    final rows = await txn.rawQuery(
      '''
SELECT o.*, r.kind AS rule_kind, r.title AS rule_title,
       r.amount_minor AS rule_amount_minor, r.account_id AS rule_account_id,
       r.category_id AS rule_category_id, r.day_of_month AS rule_day,
       r.remind_days_before AS rule_remind, r.is_active AS rule_active,
       r.note AS rule_note
FROM recurring_occurrences o
JOIN recurring_rules r ON r.id = o.rule_id
WHERE o.id = ?
''',
      [occurrenceId],
    );
    if (rows.isEmpty) {
      throw const InvalidRecurringException(
        'This month no longer exists. Refresh and try again.',
      );
    }
    final row = rows.first;
    return RecurringItem(
      rule: RecurringRule(
        id: row['rule_id'] as int,
        kind: TransactionType.fromCode(row['rule_kind'] as String),
        title: row['rule_title'] as String,
        amountMinor: row['rule_amount_minor'] as int?,
        accountId: row['rule_account_id'] as int,
        categoryId: row['rule_category_id'] as int,
        dayOfMonth: row['rule_day'] as int?,
        remindDaysBefore: row['rule_remind'] as int,
        isActive: row['rule_active'] == 1,
        note: row['rule_note'] as String?,
      ),
      occurrence: _occurrenceFromRow(row),
    );
  }

  ({TransactionType type, int amountMinor, String occurredOn, String note})
  _draft(RecurringRule rule, int amountMinor, String occurredOn) {
    try {
      return RecurringMath.confirmDraft(
        rule: rule,
        amountMinor: amountMinor,
        occurredOn: occurredOn,
      );
    } on ArgumentError catch (error) {
      throw InvalidRecurringException(error.message.toString());
    }
  }

  String _validate({
    required TransactionType kind,
    required String title,
    required int? amountMinor,
    required int? dayOfMonth,
    required int remindDaysBefore,
  }) {
    if (kind == TransactionType.transfer) {
      throw const InvalidRecurringException(
        'Recurring is for income or expense, not transfers.',
      );
    }
    final clean = title.trim();
    if (clean.isEmpty) {
      throw const InvalidRecurringException('Give it a name, like Salary.');
    }
    if (amountMinor != null && amountMinor <= 0) {
      throw const InvalidRecurringException(
        'The expected amount must be greater than zero, '
        'or left empty when it varies.',
      );
    }
    if (dayOfMonth != null && (dayOfMonth < 1 || dayOfMonth > 31)) {
      throw const InvalidRecurringException(
        'The day of the month must be 1 to 31, '
        'or left empty for any day.',
      );
    }
    if (remindDaysBefore < 0 || remindDaysBefore > 30) {
      throw const InvalidRecurringException(
        'Remind 0 to 30 days before the due day.',
      );
    }
    return clean;
  }

  /// The account must exist and be active (an edit may keep the
  /// account the rule already had, even if it was archived since);
  /// the category must exist and match the kind.
  Future<void> _validateAccountAndCategory(
    Transaction txn,
    TransactionType kind,
    int accountId,
    int categoryId, {
    int? keepAccountId,
    bool categoryMayBeArchived = false,
  }) async {
    final accounts = await txn.query(
      'accounts',
      columns: ['is_archived'],
      where: 'id = ?',
      whereArgs: [accountId],
    );
    if (accounts.isEmpty) {
      throw const InvalidRecurringException(
        'The chosen account no longer exists. Please choose another one.',
      );
    }
    if (accounts.first['is_archived'] == 1 && accountId != keepAccountId) {
      throw const InvalidRecurringException(
        'The chosen account is archived. Please choose an active account.',
      );
    }
    final categories = await txn.query(
      'categories',
      columns: ['kind', 'is_archived'],
      where: 'id = ?',
      whereArgs: [categoryId],
    );
    if (categories.isEmpty || categories.first['kind'] != kind.code) {
      throw InvalidRecurringException(
        'This category cannot be used for ${kind.label.toLowerCase()}.',
      );
    }
    if (!categoryMayBeArchived && categories.first['is_archived'] == 1) {
      throw const InvalidRecurringException(
        'The chosen category is archived. Please choose an active category.',
      );
    }
  }

  RecurringRule _ruleFromRow(Map<String, Object?> row) {
    return RecurringRule(
      id: row['id'] as int,
      kind: TransactionType.fromCode(row['kind'] as String),
      title: row['title'] as String,
      amountMinor: row['amount_minor'] as int?,
      accountId: row['account_id'] as int,
      accountName: row['account_name'] as String?,
      categoryId: row['category_id'] as int,
      categoryName: row['category_name'] as String?,
      dayOfMonth: row['day_of_month'] as int?,
      remindDaysBefore: row['remind_days_before'] as int,
      isActive: row['is_active'] == 1,
      note: row['note'] as String?,
    );
  }

  RecurringOccurrence _occurrenceFromRow(Map<String, Object?> row) {
    return RecurringOccurrence(
      id: row['id'] as int,
      ruleId: row['rule_id'] as int,
      period: row['period'] as String,
      status: OccurrenceStatus.fromCode(row['status'] as String),
      transactionId: row['transaction_id'] as int?,
      snoozedUntil: row['snoozed_until'] as String?,
      confirmedAmountMinor: row['confirmed_amount_minor'] as int?,
      confirmedOn: row['confirmed_on'] as String?,
      confirmedAccountName: row['confirmed_account_name'] as String?,
    );
  }

  String? _cleanText(String? text) {
    final clean = text?.trim();
    return (clean == null || clean.isEmpty) ? null : clean;
  }
}
