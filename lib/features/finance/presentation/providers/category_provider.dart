import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/database/database_providers.dart';
import '../../data/category_repository.dart';
import '../../domain/category.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  return CategoryRepository(ref.watch(appDatabaseProvider));
});

/// All income and expense categories (the form picks the right ones).
final categoriesProvider = FutureProvider<List<Category>>((ref) {
  return ref.watch(categoryRepositoryProvider).getActiveCategories();
});

/// Archived categories, shown in the Archived section of the category
/// manage screen so they can be unarchived or deleted.
final archivedCategoriesProvider = FutureProvider.autoDispose<List<Category>>((
  ref,
) {
  return ref.watch(categoryRepositoryProvider).getArchivedCategories();
});
