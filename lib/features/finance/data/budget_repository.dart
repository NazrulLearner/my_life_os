import '../../../core/database/app_database.dart';
import '../../../core/utils/app_dates.dart';
import '../domain/budget.dart';
import '../domain/budget_month.dart';

/// Thrown when a budget change is not allowed. The message is safe to show.
class InvalidBudgetException implements Exception {
  const InvalidBudgetException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Reads and writes monthly budgets. All budget SQL lives here.
///
/// RULES:
///  - A budget is for an EXPENSE category only.
///  - A budget can only be CREATED for an ACTIVE (not archived) category.
///    Existing budgets of a category that is archived later are kept.
///  - One budget per category per month.
///  - "Spent" counts expenses only (never income, never transfers):
///      past month    -> the whole month
///      current month -> up to today
///      future month  -> nothing
class BudgetRepository {
  BudgetRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  static const String _budgetsSql = '''
SELECT b.id, b.category_id, b.amount_minor,
       c.name AS category_name, c.is_archived AS category_archived
FROM budgets b
JOIN categories c ON c.id = b.category_id
WHERE b.month = ?
ORDER BY c.is_archived, c.sort_order, c.name
''';

  // Only type = 'expense' rows. Transfers have no category and income rows
  // are excluded by the type, so neither can ever count as spending.
  static const String _spentSql = '''
SELECT category_id, SUM(amount_minor) AS spent_minor
FROM transactions
WHERE type = 'expense'
  AND occurred_on >= ?
  AND occurred_on <= ?
GROUP BY category_id
''';

  /// [today] is 'YYYY-MM-DD'. Leave it out to use the phone's date.
  Future<BudgetSummary> getSummary(BudgetMonth month, {String? today}) async {
    final db = await _appDatabase.database;
    final now = today ?? AppDates.today();
    final window = month.spendingWindow(now);

    return db.transaction((txn) async {
      final budgetRows = await txn.rawQuery(_budgetsSql, [month.key]);

      final spentByCategory = <int, int>{};
      if (window != null) {
        final spentRows = await txn.rawQuery(
          _spentSql,
          [window.start, window.end],
        );
        for (final row in spentRows) {
          spentByCategory[row['category_id'] as int] =
              (row['spent_minor'] as num).toInt();
        }
      }

      final budgets = <Budget>[
        for (final row in budgetRows)
          Budget(
            id: row['id'] as int,
            categoryId: row['category_id'] as int,
            categoryName: row['category_name'] as String,
            categoryArchived: row['category_archived'] == 1,
            month: month,
            amountMinor: (row['amount_minor'] as num).toInt(),
            spentMinor: spentByCategory[row['category_id'] as int] ?? 0,
          ),
      ];

      final budgetedIds = {for (final item in budgets) item.categoryId};
      var unbudgeted = 0;
      spentByCategory.forEach((categoryId, spent) {
        if (!budgetedIds.contains(categoryId)) unbudgeted += spent;
      });

      return BudgetSummary(
        month: month,
        phase: month.phaseFor(now),
        budgets: budgets,
        unbudgetedSpentMinor: unbudgeted,
      );
    });
  }

  Future<void> add({
    required BudgetMonth month,
    required int categoryId,
    required int amountMinor,
  }) async {
    _validateAmount(amountMinor);
    final db = await _appDatabase.database;

    await db.transaction((txn) async {
      final categories = await txn.query(
        'categories',
        columns: ['kind', 'is_archived'],
        where: 'id = ?',
        whereArgs: [categoryId],
      );
      if (categories.isEmpty) {
        throw const InvalidBudgetException(
          'The chosen category no longer exists. Please choose another one.',
        );
      }
      if (categories.first['kind'] != 'expense') {
        throw const InvalidBudgetException(
          'Budgets can only be set for expense categories.',
        );
      }
      if (categories.first['is_archived'] == 1) {
        throw const InvalidBudgetException(
          'This category is archived. New budgets cannot be created for it.',
        );
      }

      final existing = await txn.query(
        'budgets',
        columns: ['id'],
        where: 'category_id = ? AND month = ?',
        whereArgs: [categoryId, month.key],
      );
      if (existing.isNotEmpty) {
        throw const InvalidBudgetException(
          'This category already has a budget for this month. '
          'Edit the existing budget instead.',
        );
      }

      await txn.insert('budgets', {
        'category_id': categoryId,
        'month': month.key,
        'amount_minor': amountMinor,
      });
    });
  }

  /// Only the amount can change. The category and month are fixed.
  Future<void> updateAmount(int id, int amountMinor) async {
    _validateAmount(amountMinor);
    final db = await _appDatabase.database;
    final count = await db.update(
      'budgets',
      {
        'amount_minor': amountMinor,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidBudgetException(
        'This budget no longer exists. Go back and refresh the list.',
      );
    }
  }

  Future<void> delete(int id) async {
    final db = await _appDatabase.database;
    final count = await db.delete('budgets', where: 'id = ?', whereArgs: [id]);
    if (count == 0) {
      throw const InvalidBudgetException(
        'This budget no longer exists. Go back and refresh the list.',
      );
    }
  }

  /// Copies the previous month's budgets into [month].
  /// NEVER overwrites: a category that already has a budget in [month] is
  /// skipped, and so is a category that has been archived since.
  Future<CopyBudgetsResult> copyFromPreviousMonth(BudgetMonth month) async {
    final previous = month.previous;
    if (previous == null) {
      return const CopyBudgetsResult(
        sourceCount: 0,
        copied: 0,
        skippedExisting: 0,
        skippedArchived: 0,
      );
    }

    final db = await _appDatabase.database;
    return db.transaction((txn) async {
      final source = await txn.rawQuery(
        '''
        SELECT b.category_id, b.amount_minor, c.is_archived
        FROM budgets b
        JOIN categories c ON c.id = b.category_id
        WHERE b.month = ?
        ''',
        [previous.key],
      );
      final existingRows = await txn.query(
        'budgets',
        columns: ['category_id'],
        where: 'month = ?',
        whereArgs: [month.key],
      );
      final existing = {for (final r in existingRows) r['category_id'] as int};

      var copied = 0;
      var skippedExisting = 0;
      var skippedArchived = 0;
      for (final row in source) {
        final categoryId = row['category_id'] as int;
        if (existing.contains(categoryId)) {
          skippedExisting++;
        } else if (row['is_archived'] == 1) {
          skippedArchived++;
        } else {
          // Plain INSERT (not "replace"), so an existing budget can never be
          // overwritten.
          await txn.insert('budgets', {
            'category_id': categoryId,
            'month': month.key,
            'amount_minor': (row['amount_minor'] as num).toInt(),
          });
          copied++;
        }
      }

      return CopyBudgetsResult(
        sourceCount: source.length,
        copied: copied,
        skippedExisting: skippedExisting,
        skippedArchived: skippedArchived,
      );
    });
  }

  void _validateAmount(int amountMinor) {
    if (amountMinor <= 0) {
      throw const InvalidBudgetException(
        'The budget amount must be greater than zero.',
      );
    }
  }
}
