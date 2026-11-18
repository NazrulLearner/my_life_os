import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../domain/category.dart';
import '../domain/category_name.dart';
import '../domain/transaction_type.dart';

/// A category change that is not allowed. [message] is safe to show.
class InvalidCategoryException implements Exception {
  const InvalidCategoryException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Reads, adds and renames income and expense categories in SQLite.
///
/// Categories are never deleted. A category keeps its id when renamed, so
/// every old transaction, budget and report stays linked to it.
class CategoryRepository {
  CategoryRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<List<Category>> getActiveCategories() async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'categories',
      columns: ['id', 'name', 'kind'],
      where: 'is_archived = 0',
      orderBy: 'kind, sort_order, id',
    );

    return rows.map((row) {
      return Category(
        id: row['id'] as int,
        name: row['name'] as String,
        kind: TransactionType.fromCode(row['kind'] as String),
      );
    }).toList();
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

  InvalidCategoryException _translate(DatabaseException error, TransactionType kind) {
    if (error.isUniqueConstraintError()) {
      return InvalidCategoryException(
        'A ${kind.label.toLowerCase()} category with this name already exists.',
      );
    }
    throw error;
  }
}
