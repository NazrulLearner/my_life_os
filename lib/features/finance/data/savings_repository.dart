import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import '../domain/delete_impact.dart';
import '../domain/savings_goal.dart';
import 'account_repository.dart';

/// Thrown when a savings change is not allowed. The message is safe to show.
class InvalidSavingsException implements Exception {
  const InvalidSavingsException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads and writes savings goals and allocations. All savings SQL is here.
///
/// RULES:
///  - An allocation reserves money INSIDE an account. No transaction is
///    created and no balance changes.
///  - Setting money aside cannot exceed the account's available money
///    (balance up to today minus what is already set aside).
///  - Taking money out cannot exceed what that goal holds in that account.
///  - Allocation dates are today or earlier.
///  - Archiving a goal releases its money and hides it, but archived
///    goals stay findable. Owner decision (2026-12-20): a goal (and a
///    single allocation record) may also be deleted, including real
///    data, after a confirmation that shows the linked-record count.
class SavingsRepository {
  SavingsRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _activeGoalsSql = '''
SELECT g.id, g.name, g.target_minor, g.target_date, g.note, g.is_archived,
       COALESCE((SELECT SUM(s.amount_minor)
                 FROM savings_allocations s
                 WHERE s.goal_id = g.id), 0) AS saved_minor
FROM savings_goals g
WHERE g.is_archived = ?
ORDER BY g.name
''';

  static const String _goalByIdSql = '''
SELECT g.id, g.name, g.target_minor, g.target_date, g.note, g.is_archived,
       COALESCE((SELECT SUM(s.amount_minor)
                 FROM savings_allocations s
                 WHERE s.goal_id = g.id), 0) AS saved_minor
FROM savings_goals g
WHERE g.id = ?
''';

  static const String _allocationsSql = '''
SELECT s.id, s.goal_id, s.account_id, a.name AS account_name,
       s.amount_minor, s.occurred_on, s.note
FROM savings_allocations s
JOIN accounts a ON a.id = s.account_id
WHERE s.goal_id = ?
ORDER BY s.occurred_on DESC, s.id DESC
''';

  static const String _byAccountSql = '''
SELECT s.account_id, a.name AS account_name, SUM(s.amount_minor) AS saved_minor
FROM savings_allocations s
JOIN accounts a ON a.id = s.account_id
WHERE s.goal_id = ?
GROUP BY s.account_id
HAVING SUM(s.amount_minor) <> 0
ORDER BY a.name
''';

  SavingsGoal _toGoal(Map<String, Object?> row) {
    return SavingsGoal(
      id: row['id'] as int,
      name: row['name'] as String,
      targetMinor: (row['target_minor'] as num).toInt(),
      savedMinor: (row['saved_minor'] as num).toInt(),
      targetDate: row['target_date'] as String?,
      note: row['note'] as String?,
      isArchived: row['is_archived'] == 1,
    );
  }

  /// All goals that are not archived.
  Future<List<SavingsGoal>> getGoals() => _getGoals(archived: false);

  /// Archived goals, so they stay findable (unarchive or delete)
  /// instead of disappearing when archived.
  Future<List<SavingsGoal>> getArchivedGoals() => _getGoals(archived: true);

  Future<List<SavingsGoal>> _getGoals({required bool archived}) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(_activeGoalsSql, [archived ? 1 : 0]);
    return rows.map(_toGoal).toList();
  }

  Future<GoalDetail> getDetail(int goalId) async {
    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final goalRows = await txn.rawQuery(_goalByIdSql, [goalId]);
      if (goalRows.isEmpty) {
        throw const InvalidSavingsException('This goal no longer exists.');
      }
      final allocationRows = await txn.rawQuery(_allocationsSql, [goalId]);
      final byAccountRows = await txn.rawQuery(_byAccountSql, [goalId]);

      return GoalDetail(
        goal: _toGoal(goalRows.first),
        allocations: [
          for (final row in allocationRows)
            SavingsAllocation(
              id: row['id'] as int,
              goalId: row['goal_id'] as int,
              accountId: row['account_id'] as int,
              accountName: row['account_name'] as String,
              amountMinor: (row['amount_minor'] as num).toInt(),
              occurredOn: row['occurred_on'] as String,
              note: row['note'] as String?,
            ),
        ],
        byAccount: [
          for (final row in byAccountRows)
            GoalAccountSaved(
              accountId: row['account_id'] as int,
              accountName: row['account_name'] as String,
              savedMinor: (row['saved_minor'] as num).toInt(),
            ),
        ],
      );
    });
  }

  // -------------------------------------------------------------------
  // Goals
  // -------------------------------------------------------------------

  Future<void> addGoal({
    required String name,
    required int targetMinor,
    required String targetDate,
    String? note,
  }) async {
    final cleanName = name.trim();
    _validateGoal(cleanName, targetMinor, targetDate);
    final today = AppDates.today();
    // A NEW goal needs a deadline that is today or later.
    if (targetDate.compareTo(today) < 0) {
      throw const InvalidSavingsException(
        'The deadline cannot be in the past. Choose today or a later date.',
      );
    }
    final db = await _appDatabase.database;

    await _translateDuplicateName(cleanName, () {
      return db.transaction((txn) async {
        await _ensureNameFree(txn, cleanName, null);
        await txn.insert('savings_goals', {
          'name': cleanName,
          'target_minor': targetMinor,
          'target_date': targetDate,
          'note': _cleanNote(note),
        });
      });
    });
  }

  Future<void> updateGoal({
    required int id,
    required String name,
    required int targetMinor,
    required String targetDate,
    String? note,
  }) async {
    final cleanName = name.trim();
    _validateGoal(cleanName, targetMinor, targetDate);
    final today = AppDates.today();
    final db = await _appDatabase.database;

    await _translateDuplicateName(cleanName, () {
      return db.transaction((txn) async {
        await _ensureNameFree(txn, cleanName, id);
        // A past deadline is only accepted when it is the goal's CURRENT
        // deadline (so an overdue goal can still be renamed or re-targeted).
        // Moving the deadline to a different past date is refused.
        if (targetDate.compareTo(today) < 0) {
          final stored = await txn.query(
            'savings_goals',
            columns: ['target_date'],
            where: 'id = ?',
            whereArgs: [id],
          );
          final storedDate = stored.isEmpty
              ? null
              : stored.first['target_date'] as String?;
          if (storedDate != targetDate) {
            throw const InvalidSavingsException(
              'The deadline cannot be in the past. Choose today or a later date.',
            );
          }
        }
        final count = await txn.update(
          'savings_goals',
          {
            'name': cleanName,
            'target_minor': targetMinor,
            'target_date': targetDate,
            'note': _cleanNote(note),
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          },
          where: 'id = ?',
          whereArgs: [id],
        );
        if (count == 0) {
          throw const InvalidSavingsException('This goal no longer exists.');
        }
      });
    });
  }

  /// Archives a goal. Money it still holds is released back to its accounts
  /// first (one "taken out" record per account), in the same database
  /// transaction, so no money is ever left locked in a hidden goal.
  Future<void> archiveGoal(int goalId) async {
    final db = await _appDatabase.database;
    final today = AppDates.today();

    await db.transaction((txn) async {
      final goalRows = await txn.rawQuery(_goalByIdSql, [goalId]);
      if (goalRows.isEmpty) {
        throw const InvalidSavingsException('This goal no longer exists.');
      }
      final byAccount = await txn.rawQuery(_byAccountSql, [goalId]);
      for (final row in byAccount) {
        final saved = (row['saved_minor'] as num).toInt();
        if (saved > 0) {
          await txn.insert('savings_allocations', {
            'goal_id': goalId,
            'account_id': row['account_id'],
            'amount_minor': -saved,
            'occurred_on': today,
            'note': 'Released when the goal was archived',
          });
        }
      }
      await txn.update(
        'savings_goals',
        {
          'is_archived': 1,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [goalId],
      );
    });
  }

  /// Brings an archived goal back. Money released when it was archived
  /// stays released; its history is still there.
  Future<void> unarchiveGoal(int goalId) async {
    final db = await _appDatabase.database;
    final count = await db.update(
      'savings_goals',
      {
        'is_archived': 0,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [goalId],
    );
    if (count == 0) {
      throw const InvalidSavingsException('This goal no longer exists.');
    }
  }

  /// Counts the allocation records [deleteGoal] would also remove, so
  /// the confirmation dialog can show them before anything is deleted.
  Future<DeleteImpact> deleteImpact(int goalId) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS allocations FROM savings_allocations '
      'WHERE goal_id = ?',
      [goalId],
    );
    return DeleteImpact(
      allocations: (rows.first['allocations'] as num).toInt(),
    );
  }

  /// Permanently deletes the goal AND all its allocation records, in
  /// one transaction. Account balances do not change (allocations only
  /// reserve money), but the "set aside" amounts are released.
  Future<void> deleteGoal(int goalId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      await txn.delete(
        'savings_allocations',
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );
      final count = await txn.delete(
        'savings_goals',
        where: 'id = ?',
        whereArgs: [goalId],
      );
      if (count == 0) {
        throw const InvalidSavingsException('This goal no longer exists.');
      }
    });
  }

  /// Permanently deletes ONE allocation record from a goal's history.
  /// The goal's saved amount and the account's set-aside amount are
  /// recalculated from the remaining records.
  Future<void> deleteAllocation(int allocationId) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      final rows = await txn.query(
        'savings_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
      );
      if (rows.isEmpty) {
        throw const InvalidSavingsException('This record no longer exists.');
      }
      final row = rows.first;
      final amount = (row['amount_minor'] as num).toInt();
      // Deleting a "set aside" record after money was released would
      // drive the goal and the account below zero and inflate the
      // money shown as available. Refuse and explain instead.
      if (amount > 0) {
        Future<int> totalAfter(String column, Object? key) async {
          final sums = await txn.rawQuery(
            'SELECT COALESCE(SUM(amount_minor), 0) AS total '
            'FROM savings_allocations WHERE $column = ?',
            [key],
          );
          return (sums.first['total'] as num).toInt() - amount;
        }

        if (await totalAfter('goal_id', row['goal_id']) < 0 ||
            await totalAfter('account_id', row['account_id']) < 0) {
          throw const InvalidSavingsException(
            'This record cannot be deleted because some of this money '
            'was already released. Delete the release record first, '
            'then delete this one.',
          );
        }
      }
      await txn.delete(
        'savings_allocations',
        where: 'id = ?',
        whereArgs: [allocationId],
      );
    });
  }

  // -------------------------------------------------------------------
  // Allocations
  // -------------------------------------------------------------------

  /// Sets [amountMinor] (a positive amount) aside for a goal inside an account.
  Future<void> setAside({
    required int goalId,
    required int accountId,
    required int amountMinor,
    required String occurredOn,
    String? note,
  }) async {
    _validateAmount(amountMinor);
    final today = AppDates.today();
    _validateAllocationDate(occurredOn, today);
    final db = await _appDatabase.database;

    await db.transaction((txn) async {
      final goalRows = await txn.rawQuery(_goalByIdSql, [goalId]);
      if (goalRows.isEmpty) {
        throw const InvalidSavingsException('This goal no longer exists.');
      }
      if (goalRows.first['is_archived'] == 1) {
        throw const InvalidSavingsException(
          'This goal is archived. You cannot add money to it.',
        );
      }

      final account = await AccountRepository.readBalance(
        txn,
        accountId,
        today,
      );
      if (account == null) {
        throw const InvalidSavingsException(
          'The chosen account no longer exists. Please choose another one.',
        );
      }
      if (account.isArchived) {
        throw const InvalidSavingsException(
          'The chosen account is archived. Please choose an active account.',
        );
      }

      final available = account.balanceMinor - account.setAsideMinor;
      if (amountMinor > available) {
        final shown = available < 0 ? 0 : available;
        throw InvalidSavingsException(
          'Only ${Money.format(shown)} is available in this account '
          '(its balance minus money already set aside). '
          'Enter a smaller amount.',
        );
      }

      await txn.insert('savings_allocations', {
        'goal_id': goalId,
        'account_id': accountId,
        'amount_minor': amountMinor,
        'occurred_on': occurredOn,
        'note': _cleanNote(note),
      });
    });
  }

  /// Takes [amountMinor] (a positive amount) out of a goal, back to the
  /// free money of the account it was set aside in.
  Future<void> release({
    required int goalId,
    required int accountId,
    required int amountMinor,
    required String occurredOn,
    String? note,
  }) async {
    _validateAmount(amountMinor);
    final today = AppDates.today();
    _validateAllocationDate(occurredOn, today);
    final db = await _appDatabase.database;

    await db.transaction((txn) async {
      final goalRows = await txn.rawQuery(_goalByIdSql, [goalId]);
      if (goalRows.isEmpty) {
        throw const InvalidSavingsException('This goal no longer exists.');
      }

      final rows = await txn.rawQuery(
        'SELECT COALESCE(SUM(amount_minor), 0) AS saved_minor '
        'FROM savings_allocations WHERE goal_id = ? AND account_id = ?',
        [goalId, accountId],
      );
      final held = (rows.first['saved_minor'] as num).toInt();
      if (amountMinor > held) {
        throw InvalidSavingsException(
          held <= 0
              ? 'This goal has no money set aside in that account.'
              : 'This goal holds only ${Money.format(held)} in that account. '
                    'Enter a smaller amount.',
        );
      }

      await txn.insert('savings_allocations', {
        'goal_id': goalId,
        'account_id': accountId,
        'amount_minor': -amountMinor,
        'occurred_on': occurredOn,
        'note': _cleanNote(note),
      });
    });
  }

  // -------------------------------------------------------------------
  // Helpers
  // -------------------------------------------------------------------

  void _validateGoal(String name, int targetMinor, String targetDate) {
    if (name.isEmpty) {
      throw const InvalidSavingsException('Enter a goal name.');
    }
    if (targetMinor <= 0) {
      throw const InvalidSavingsException(
        'The target amount must be greater than zero.',
      );
    }
    if (!AppDates.isValidDbDate(targetDate)) {
      throw const InvalidSavingsException(
        'Choose a deadline. It must be a real date.',
      );
    }
  }

  void _validateAmount(int amountMinor) {
    if (amountMinor <= 0) {
      throw const InvalidSavingsException(
        'The amount must be greater than zero.',
      );
    }
  }

  void _validateAllocationDate(String occurredOn, String today) {
    if (!AppDates.isValidDbDate(occurredOn)) {
      throw const InvalidSavingsException('The date is not a real date.');
    }
    if (occurredOn.compareTo(today) > 0) {
      throw const InvalidSavingsException(
        'The date cannot be in the future. Choose today or an earlier date.',
      );
    }
  }

  Future<void> _ensureNameFree(
    DatabaseExecutor db,
    String name,
    int? exceptId,
  ) async {
    final rows = await db.query(
      'savings_goals',
      columns: ['id'],
      where: exceptId == null
          ? 'name = ? COLLATE NOCASE'
          : 'name = ? COLLATE NOCASE AND id <> ?',
      whereArgs: exceptId == null ? [name] : [name, exceptId],
    );
    if (rows.isNotEmpty) throw _duplicateName(name);
  }

  InvalidSavingsException _duplicateName(String name) {
    return InvalidSavingsException(
      'A goal called "$name" already exists (it may be archived). '
      'Choose another name.',
    );
  }

  /// Turns the database's "name already used" error (a race) into a clear one.
  Future<void> _translateDuplicateName(
    String name,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on DatabaseException catch (error) {
      if (error.isUniqueConstraintError()) throw _duplicateName(name);
      rethrow;
    }
  }

  String? _cleanNote(String? note) {
    final text = note?.trim();
    return (text == null || text.isEmpty) ? null : text;
  }
}
