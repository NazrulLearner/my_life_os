import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../domain/category.dart';
import '../domain/category_name.dart';
import '../domain/delete_impact.dart';
import '../domain/transaction_type.dart';

/// A category change that is not allowed. [message] is safe to show.
class InvalidCategoryException implements Exception {
  const InvalidCategoryException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads, adds, renames, archives and deletes income/expense categories.
///
/// A category keeps its id when renamed, so every old transaction, budget
/// and report stays linked to it. Owner decision (2026-12-20): a category
/// may also be deleted (including real data) after a confirmation that
/// shows how many transactions and budgets will be deleted with it;
/// archiving only hides it, and archived categories stay findable.
class CategoryRepository {
  CategoryRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<List<Category>> getActiveCategories() =>
      _getCategories(archived: false);

  /// Archived categories, so they stay findable (unarchive or delete)
  /// instead of disappearing when archived.
  Future<List<Category>> getArchivedCategories() =>
      _getCategories(archived: true);

  Future<List<Category>> _getCategories({required bool archived}) async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'categories',
      columns: ['id', 'name', 'kind', 'is_archived'],
      where: 'is_archived = ?',
      whereArgs: [archived ? 1 : 0],
      orderBy: 'kind, sort_order, id',
    );

    return rows.map((row) {
      return Category(
        id: row['id'] as int,
        name: row['name'] as String,
        kind: TransactionType.fromCode(row['kind'] as String),
        isArchived: row['is_archived'] == 1,
      );
    }).toList();
  }

  /// Hides the category from pickers. Its transactions, budgets and
  /// reports are kept, and it stays visible in the Archived section.
  Future<void> archiveCategory(int id) => _setArchived(id, true);

  /// Brings an archived category back.
  Future<void> unarchiveCategory(int id) => _setArchived(id, false);

  Future<void> _setArchived(int id, bool archived) async {
    final db = await _appDatabase.database;
    final count = await db.update(
      'categories',
      {'is_archived': archived ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
    if (count == 0) {
      throw const InvalidCategoryException('This category no longer exists.');
    }
  }

  /// Counts the linked rows [deleteCategory] would also remove, so the
  /// confirmation dialog can show them before anything is deleted.
  Future<DeleteImpact> deleteImpact(int id) async {
    final db = await _appDatabase.database;
    final rows = await db.rawQuery(
      '''
      SELECT
        (SELECT COUNT(*) FROM transactions WHERE category_id = ?)
          AS transactions,
        (SELECT COUNT(*) FROM budgets WHERE category_id = ?) AS budgets,
        (SELECT COUNT(*) FROM remittances
          WHERE transaction_id IN
            (SELECT id FROM transactions WHERE category_id = ?))
          AS remittances,
        (SELECT COUNT(*) FROM work_receipts
          WHERE transaction_id IN
            (SELECT id FROM transactions WHERE category_id = ?))
          AS work_receipts,
        (SELECT COUNT(*) FROM recurring_rules WHERE category_id = ?)
          AS recurring_rules,
        (SELECT COUNT(*) FROM bills WHERE category_id = ?) AS bills,
        (SELECT COUNT(*) FROM bill_payments
          WHERE bill_id IN (SELECT id FROM bills WHERE category_id = ?)
             OR transaction_id IN
               (SELECT id FROM transactions WHERE category_id = ?))
          AS bill_payments,
        (SELECT COUNT(*) FROM salary_slips
          WHERE transaction_id IN
            (SELECT id FROM transactions WHERE category_id = ?))
          AS salary_slips,
        (SELECT COUNT(*) FROM salary_deductions
          WHERE slip_id IN (SELECT id FROM salary_slips
            WHERE transaction_id IN
              (SELECT id FROM transactions WHERE category_id = ?)))
          AS salary_deductions,
        (SELECT COUNT(*) FROM home_entries
          WHERE remittance_id IN (SELECT id FROM remittances
            WHERE transaction_id IN
              (SELECT id FROM transactions WHERE category_id = ?)))
          AS home_entries
      ''',
      [id, id, id, id, id, id, id, id, id, id, id],
    );
    final row = rows.first;
    return DeleteImpact(
      transactions: (row['transactions'] as num).toInt(),
      budgets: (row['budgets'] as num).toInt(),
      remittances: (row['remittances'] as num).toInt(),
      workReceipts: (row['work_receipts'] as num).toInt(),
      recurringRules: (row['recurring_rules'] as num).toInt(),
      bills: (row['bills'] as num).toInt(),
      billPayments: (row['bill_payments'] as num).toInt(),
      salarySlips: (row['salary_slips'] as num).toInt(),
      salaryDeductions: (row['salary_deductions'] as num).toInt(),
      homeEntries: (row['home_entries'] as num).toInt(),
    );
  }

  /// Permanently deletes the category AND its linked data, in one
  /// transaction: recurring rules in this category, remittances whose
  /// expense transaction is in this
  /// category (for the "Remittance" category that is every remittance),
  /// its transactions (which changes account balances) and its budgets.
  /// A remittance without its expense transaction would be a record of
  /// money that no balance counts, so it is deleted too, never orphaned.
  /// See the owner decision in the class doc above.
  Future<void> deleteCategory(int id) async {
    final db = await _appDatabase.database;
    await db.transaction((txn) async {
      // Recurring rules in this category go too (their months
      // first). A confirmed month of another rule whose transaction
      // is in this category (the rule was edited since) becomes
      // "skipped", so the month never asks and posts again.
      await txn.rawDelete(
        'DELETE FROM recurring_occurrences WHERE rule_id IN '
        '(SELECT id FROM recurring_rules WHERE category_id = ?)',
        [id],
      );
      await txn.delete(
        'recurring_rules',
        where: 'category_id = ?',
        whereArgs: [id],
      );
      await txn.rawUpdate(
        "UPDATE recurring_occurrences SET status = 'skipped', "
        'transaction_id = NULL, snoozed_until = NULL '
        'WHERE transaction_id IN '
        '(SELECT id FROM transactions WHERE category_id = ?)',
        [id],
      );
      // Barir hishab entries linked to remittances deleted below
      // go first (they point at those remittances).
      await txn.rawDelete(
        'DELETE FROM home_entries WHERE remittance_id IN '
        '(SELECT id FROM remittances WHERE transaction_id IN '
        '(SELECT id FROM transactions WHERE category_id = ?))',
        [id],
      );
      // Bills in this category go with all their payments; their
      // payment transactions (on any account) go too, or balances
      // would keep expenses from a deleted bill. A payment whose
      // expense is in this category but whose bill is not also
      // goes, like a work receipt below.
      final billPaymentTx = await txn.rawQuery(
        'SELECT transaction_id FROM bill_payments '
        'WHERE bill_id IN (SELECT id FROM bills WHERE category_id = ?)',
        [id],
      );
      await txn.rawDelete(
        'DELETE FROM bill_payments '
        'WHERE bill_id IN (SELECT id FROM bills WHERE category_id = ?) '
        'OR transaction_id IN '
        '(SELECT id FROM transactions WHERE category_id = ?)',
        [id, id],
      );
      for (final row in billPaymentTx) {
        await txn.delete(
          'transactions',
          where: 'id = ?',
          whereArgs: [row['transaction_id']],
        );
      }
      await txn.delete('bills', where: 'category_id = ?', whereArgs: [id]);
      // Salary slips whose income is in this category go with
      // their deductions, like work receipts below: a slip
      // without its income transaction would claim money no
      // balance counts.
      await txn.rawDelete(
        'DELETE FROM salary_deductions WHERE slip_id IN '
        '(SELECT id FROM salary_slips WHERE transaction_id IN '
        '(SELECT id FROM transactions WHERE category_id = ?))',
        [id],
      );
      await txn.rawDelete(
        'DELETE FROM salary_slips WHERE transaction_id IN '
        '(SELECT id FROM transactions WHERE category_id = ?)',
        [id],
      );
      await txn.delete(
        'remittances',
        where:
            'transaction_id IN '
            '(SELECT id FROM transactions WHERE category_id = ?)',
        whereArgs: [id],
      );
      // Work receipts whose income is in this category (for the
      // "Work income" category that is every receipt with an account)
      // go too, with each entry's received total recalculated.
      final receiptEntries = await txn.query(
        'work_receipts',
        columns: ['work_entry_id'],
        where:
            'transaction_id IN '
            '(SELECT id FROM transactions WHERE category_id = ?)',
        whereArgs: [id],
      );
      await txn.delete(
        'work_receipts',
        where:
            'transaction_id IN '
            '(SELECT id FROM transactions WHERE category_id = ?)',
        whereArgs: [id],
      );
      for (final entryId
          in receiptEntries.map((r) => r['work_entry_id'] as int).toSet()) {
        await txn.rawUpdate(
          'UPDATE work_entries SET received_minor = COALESCE('
          '(SELECT SUM(amount_minor) FROM work_receipts '
          'WHERE work_entry_id = ?), 0) WHERE id = ?',
          [entryId, entryId],
        );
      }
      await txn.delete(
        'transactions',
        where: 'category_id = ?',
        whereArgs: [id],
      );
      await txn.delete('budgets', where: 'category_id = ?', whereArgs: [id]);
      final count = await txn.delete(
        'categories',
        where: 'id = ?',
        whereArgs: [id],
      );
      if (count == 0) {
        throw const InvalidCategoryException('This category no longer exists.');
      }
    });
  }

  /// Adds a category to Income or Expense and returns it.
  Future<Category> addCategory({
    required TransactionType kind,
    required String name,
  }) async {
    if (!kind.hasCategory) {
      throw const InvalidCategoryException(
        'Only Income and Expense have categories.',
      );
    }
    final error = CategoryName.validate(name);
    if (error != null) throw InvalidCategoryException(error);
    final cleanName = CategoryName.clean(name);

    final db = await _appDatabase.database;
    try {
      final id = await db.transaction((txn) async {
        await _ensureNameFree(txn, kind.code, cleanName, null);
        // New categories go to the end of their own list.
        final order = await txn.rawQuery(
          'SELECT COALESCE(MAX(sort_order), 0) + 1 AS next '
          'FROM categories WHERE kind = ?',
          [kind.code],
        );
        return txn.insert('categories', {
          'name': cleanName,
          'kind': kind.code,
          'sort_order': (order.first['next'] as num).toInt(),
        });
      });
      return Category(id: id, name: cleanName, kind: kind);
    } on DatabaseException catch (error) {
      throw _translate(error, kind);
    }
  }

  /// Renames a category. Its type can never change.
  Future<void> renameCategory({required int id, required String name}) async {
    final error = CategoryName.validate(name);
    if (error != null) throw InvalidCategoryException(error);
    final cleanName = CategoryName.clean(name);

    final db = await _appDatabase.database;
    TransactionType? kind;
    try {
      await db.transaction((txn) async {
        final rows = await txn.query(
          'categories',
          columns: ['kind'],
          where: 'id = ?',
          whereArgs: [id],
        );
        if (rows.isEmpty) {
          throw const InvalidCategoryException(
            'This category no longer exists.',
          );
        }
        kind = TransactionType.fromCode(rows.first['kind'] as String);
        await _ensureNameFree(txn, rows.first['kind'] as String, cleanName, id);
        await txn.update(
          'categories',
          {'name': cleanName},
          where: 'id = ?',
          whereArgs: [id],
        );
      });
    } on DatabaseException catch (error) {
      throw _translate(error, kind ?? TransactionType.expense);
    }
  }

  /// Fails when another category of the SAME type already has this name
  /// (ignoring capital letters and extra spaces). Archived categories count
  /// too, because the database would still refuse an identical name.
  Future<void> _ensureNameFree(
    Transaction txn,
    String kindCode,
    String cleanName,
    int? ignoreId,
  ) async {
    final rows = await txn.query(
      'categories',
      columns: ['id', 'name'],
      where: 'kind = ?',
      whereArgs: [kindCode],
    );
    final wanted = CategoryName.key(cleanName);
    for (final row in rows) {
      if (row['id'] == ignoreId) continue;
      if (CategoryName.key(row['name'] as String) == wanted) {
        final label = TransactionType.fromCode(kindCode).label.toLowerCase();
        throw InvalidCategoryException(
          'An $label category named "${row['name']}" already exists.',
        );
      }
    }
  }

  InvalidCategoryException _translate(
    DatabaseException error,
    TransactionType kind,
  ) {
    if (error.isUniqueConstraintError()) {
      return InvalidCategoryException(
        'A ${kind.label.toLowerCase()} category with this name already exists.',
      );
    }
    throw error;
  }
}
