import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

/// Gives any feature access to the database.
/// Feature code (like finance) reads the database through this provider.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return AppDatabase.instance;
});
