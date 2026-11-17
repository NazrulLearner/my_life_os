import '../../../core/database/app_database.dart';
import '../domain/category.dart';
import '../domain/transaction_type.dart';

/// Reads the income and expense categories from SQLite.
class CategoryRepository {
  CategoryRepository(this._appDatabase);

  final AppDatabase _appDatabase;

  Future<List<Category>> getActiveCategories() async {
    final db = await _appDatabase.database;
    final rows = await db.query(
      'categories',
      columns: ['id', 'name', 'kind'],
      where: 'is_archived = 0',
      orderBy: 'kind, sort_order',
    );

    return rows.map((row) {
      return Category(
        id: row['id'] as int,
        name: row['name'] as String,
        kind: TransactionType.fromCode(row['kind'] as String),
      );
    }).toList();
  }
}
