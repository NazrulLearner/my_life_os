import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

import '../constants/app_constants.dart';
import 'migration_checks.dart';
import 'migrations.dart';

/// Thrown when the database on the phone is NEWER than this build of the app
/// understands (for example an old copy of the project was run on a phone
/// that already has newer data). The app refuses to open it, so the data is
/// left exactly as it is.
class DatabaseTooNewException implements Exception {
  const DatabaseTooNewException({
    required this.databaseVersion,
    required this.appVersion,
  });

  final int databaseVersion;
  final int appVersion;

  @override
  String toString() =>
      'This phone has database version $databaseVersion, but this build of '
      'the app only understands version $appVersion. Run the latest code of '
      'the app. Your data was not changed.';
}

/// Opens the SQLite database and keeps its structure up to date.
class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  Future<Database>? _opening;

  Future<Database> get database => _opening ??= _open();

  Future<Database> _open() async {
    final folder = await getDatabasesPath();
    final path = p.join(folder, AppConstants.databaseFileName);

    try {
      return await openDatabase(
        path,
        version: Migrations.latestVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await _applyMigrations(db, from: 0, to: version);
        },
        onUpgrade: (db, oldVersion, newVersion) async {
          await _applyMigrations(db, from: oldVersion, to: newVersion);
        },
        // WITHOUT this, sqflite quietly lowers the saved database version
        // when an older build opens a newer database. The saved version then
        // disagrees with the migration history, and the next upgrade tries to
        // run a migration a second time. Refusing to open prevents that.
        // Throwing here rolls everything back, so nothing is changed.
        onDowngrade: (db, oldVersion, newVersion) async {
          throw DatabaseTooNewException(
            databaseVersion: oldVersion,
            appVersion: newVersion,
          );
        },
      );
    } catch (_) {
      // Allow a later retry if opening the database fails.
      _opening = null;
      rethrow;
    }
  }

  Future<void> _applyMigrations(
    Database db, {
    required int from,
    required int to,
  }) async {
    for (final migration in Migrations.all) {
      if (migration.version <= from || migration.version > to) {
        continue;
      }

      final tableExists = await _tableExists(db, 'schema_migrations');

      // Already recorded as applied: do not run it again. Instead, look at
      // the real tables to make sure the record is telling the truth.
      if (tableExists && await _isMigrationApplied(db, migration.version)) {
        await MigrationChecks.verify(db, migration.version);
        continue;
      }

      // sqflite manages the transaction around onCreate/onUpgrade.
      // Do not start another transaction here.
      for (final sql in migration.statements) {
        await db.execute(sql);
      }

      await db.insert('schema_migrations', {
        'version': migration.version,
        'description': migration.description,
        'applied_at': DateTime.now().toUtc().toIso8601String(),
      });

      // Make sure the migration really produced what it promised.
      // If not, the whole upgrade is rolled back.
      await MigrationChecks.verify(db, migration.version);
    }
  }

  Future<bool> _tableExists(Database db, String tableName) async {
    final result = await db.rawQuery(
      '''
      SELECT name
      FROM sqlite_master
      WHERE type = 'table' AND name = ?
      ''',
      [tableName],
    );

    return result.isNotEmpty;
  }

  Future<bool> _isMigrationApplied(Database db, int version) async {
    final result = await db.query(
      'schema_migrations',
      columns: ['version'],
      where: 'version = ?',
      whereArgs: [version],
      limit: 1,
    );

    return result.isNotEmpty;
  }
}
