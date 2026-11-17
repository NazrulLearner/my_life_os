import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_providers.dart';
import '../../../finance/presentation/providers/account_provider.dart';

/// A small health report of the database, shown on the dashboard for now.
class DatabaseStatus {
  const DatabaseStatus({
    required this.schemaVersion,
    required this.currency,
    required this.accountCount,
    required this.categoryCount,
  });

  final int schemaVersion;
  final String currency;
  final int accountCount;
  final int categoryCount;
}

/// Reads real data from the database (not hardcoded).
final databaseStatusProvider = FutureProvider<DatabaseStatus>((ref) async {
  // Reading the finance accounts also makes this card refresh whenever an
  // account is added or archived. (Watch first, then wait.)
  final accountsFuture = ref.watch(accountsProvider.future);
  final db = await ref.watch(appDatabaseProvider).database;

  final version =
      Sqflite.firstIntValue(
        await db.rawQuery('SELECT MAX(version) FROM schema_migrations'),
      ) ??
      0;

  final settings = await db.query(
    'app_settings',
    columns: ['value'],
    where: 'key = ?',
    whereArgs: ['currency'],
  );

  final accounts = (await accountsFuture).length;

  final categories =
      Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM categories'),
      ) ??
      0;

  return DatabaseStatus(
    schemaVersion: version,
    currency: settings.isEmpty ? '-' : settings.first['value'] as String,
    accountCount: accounts,
    categoryCount: categories,
  );
});
