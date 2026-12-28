import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_text.dart';
import '../../../../core/i18n/language_scope.dart';
import '../../data/category_repository.dart';
import '../../domain/category.dart';
import '../../domain/transaction_type.dart';
import '../providers/budget_provider.dart';
import '../providers/category_provider.dart';
import '../providers/monthly_report_provider.dart';
import '../providers/finance_refresh.dart';
import '../providers/transaction_provider.dart';
import '../widgets/finance_delete_actions.dart';
import '../widgets/category_name_dialog.dart';

/// Lists the categories of ONE type (Income or Expense) so they can be
/// renamed, added to, archived or deleted. Archived categories stay
/// visible in their own section below (unarchive or delete).
class CategoryManageScreen extends ConsumerWidget {
  const CategoryManageScreen({super.key, required this.kind});

  final TransactionType kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          context.tr(
            '${kind.label} categories',
            '${kind.code == 'income' ? 'আয়ের' : 'খরচের'} ক্যাটাগরি',
          ),
        ),
      ),
      body: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.tr(
                    ErrorText.friendly(error, action: 'load categories'),
                    'ক্যাটাগরি লোড করা যায়নি। আবার চেষ্টা করুন।',
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(categoriesProvider),
                  child: Text(context.tr('Try again', 'আবার চেষ্টা করুন')),
                ),
              ],
            ),
          ),
        ),
        data: (all) {
          final list = all.where((c) => c.kind == kind).toList();
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  context.tr(
                    'Rename a category any time. Old transactions and reports '
                        'keep their link and show the new name. Archive hides a '
                        'category; delete removes it permanently (you will see '
                        'how many transactions and budgets go with it).',
                    'যেকোনো সময় ক্যাটাগরির নাম বদলাতে পারবেন। পুরনো লেনদেন '
                        'ও রিপোর্টে নতুন নাম দেখাবে। আর্কাইভ করলে ক্যাটাগরি '
                        'লুকানো থাকবে; মুছলে স্থায়ীভাবে যাবে (কয়টি লেনদেন ও '
                        'বাজেট সঙ্গে যাবে তা দেখতে পাবেন)।',
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final category in list)
                ListTile(
                  title: Text(
                    category.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: PopupMenuButton<String>(
                    tooltip: context.tr('Category actions', 'ক্যাটাগরির কাজ'),
                    onSelected: (action) => switch (action) {
                      'rename' => _rename(context, ref, category),
                      'archive' => _archive(context, ref, category),
                      _ => confirmAndDeleteCategory(context, ref, category),
                    },
                    itemBuilder: (context) => [
                      PopupMenuItem(
                        value: 'rename',
                        child: Text(context.tr('Rename', 'নাম বদলান')),
                      ),
                      PopupMenuItem(
                        value: 'archive',
                        child: Text(context.tr('Archive', 'আর্কাইভ করুন')),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: Text(
                          context.tr('Delete permanently', 'স্থায়ীভাবে মুছুন'),
                        ),
                      ),
                    ],
                  ),
                  onTap: () => _rename(context, ref, category),
                ),
              _ArchivedCategoriesSection(kind: kind),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => addCategory(context, ref, kind),
        icon: const Icon(Icons.add),
        label: Text(context.tr('New category', 'নতুন ক্যাটাগরি')),
      ),
    );
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    final repository = ref.read(categoryRepositoryProvider);
    final saved = await CategoryNameDialog.show(
      context,
      title: context.tr('Rename category', 'ক্যাটাগরির নাম বদলান'),
      initialName: category.name,
      submit: (name) => _guard(
        context,
        () => repository.renameCategory(id: category.id, name: name),
        'rename the category',
        'ক্যাটাগরির নাম বদলানো যায়নি। আবার চেষ্টা করুন।',
      ),
    );
    if (saved == true) refreshCategoryData(ref);
  }

  Future<void> _archive(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    try {
      await ref.read(categoryRepositoryProvider).archiveCategory(category.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Category "${category.name}" archived. Find it under '
                  '"Archived categories" below.',
              '"${category.name}" ক্যাটাগরি আর্কাইভ হয়েছে। নিচে '
                  '"আর্কাইভ করা ক্যাটাগরি"-তে পাবেন।',
            ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidCategoryException
                  ? error.message
                  : ErrorText.friendly(error, action: 'archive the category'),
              'ক্যাটাগরিটি আর্কাইভ করা যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }
}

/// Archived categories of this type, with Unarchive and Delete, so
/// archiving never makes a category disappear.
class _ArchivedCategoriesSection extends ConsumerWidget {
  const _ArchivedCategoriesSection({required this.kind});

  final TransactionType kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archived = ref.watch(archivedCategoriesProvider);
    if (archived.hasError) {
      return ArchivedErrorRow(
        label: 'archived categories',
        onRetry: () => ref.invalidate(archivedCategoriesProvider),
      );
    }
    final list = (archived.value ?? const <Category>[])
        .where((c) => c.kind == kind)
        .toList();
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
          child: Text(
            context.tr(
              'Archived categories (${list.length})',
              'আর্কাইভ করা ক্যাটাগরি (${list.length})',
            ),
            style: theme.textTheme.titleSmall,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            context.tr(
              'Hidden from the pickers. Unarchive to use one again, '
                  'or delete it permanently.',
              'বাছাইয়ের তালিকায় দেখাবে না। আবার ব্যবহার করতে আর্কাইভ '
                  'থেকে ফেরান, অথবা স্থায়ীভাবে মুছে ফেলুন।',
            ),
            style: theme.textTheme.bodySmall,
          ),
        ),
        for (final category in list)
          ListTile(
            leading: const Icon(Icons.archive_outlined),
            title: Text(category.name),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.unarchive_outlined),
                  tooltip: context.tr('Unarchive', 'আর্কাইভ থেকে ফেরান'),
                  onPressed: () => _unarchive(context, ref, category),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: context.tr(
                    'Delete permanently',
                    'স্থায়ীভাবে মুছুন',
                  ),
                  onPressed: () =>
                      confirmAndDeleteCategory(context, ref, category),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _unarchive(
    BuildContext context,
    WidgetRef ref,
    Category category,
  ) async {
    try {
      await ref.read(categoryRepositoryProvider).unarchiveCategory(category.id);
      refreshAllFinanceData(ref);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              'Category "${category.name}" unarchived',
              '"${category.name}" ক্যাটাগরি আর্কাইভ থেকে ফিরেছে',
            ),
          ),
        ),
      );
    } catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.tr(
              error is InvalidCategoryException
                  ? error.message
                  : ErrorText.friendly(error, action: 'unarchive the category'),
              'ক্যাটাগরিটি আর্কাইভ থেকে ফেরানো যায়নি। আবার চেষ্টা করুন।',
            ),
          ),
        ),
      );
    }
  }
}

/// Opens the "new category" dialog. Returns the saved category, or null if
/// the person cancelled. Shared by the transaction form and the manage screen.
Future<Category?> addCategory(
  BuildContext context,
  WidgetRef ref,
  TransactionType kind,
) async {
  final repository = ref.read(categoryRepositoryProvider);
  Category? created;
  final saved = await CategoryNameDialog.show(
    context,
    title: context.tr(
      'New ${kind.label.toLowerCase()} category',
      'নতুন ${kind.code == 'income' ? 'আয়ের' : 'খরচের'} ক্যাটাগরি',
    ),
    actionLabel: context.tr('Add', 'যোগ করুন'),
    submit: (name) => _guard(
      context,
      () async {
        created = await repository.addCategory(kind: kind, name: name);
      },
      'add the category',
      'ক্যাটাগরি যোগ করা যায়নি। আবার চেষ্টা করুন।',
    ),
  );
  if (saved == true && created != null) {
    refreshCategoryData(ref);
    return created;
  }
  return null;
}

/// Runs a save and turns a failure into a message for the dialog.
Future<String?> _guard(
  BuildContext context,
  Future<void> Function() action,
  String what,
  String bangla,
) async {
  try {
    await action();
    return null;
  } on InvalidCategoryException catch (error) {
    return context.tr(error.message, bangla);
  } catch (error) {
    return context.tr(ErrorText.friendly(error, action: what), bangla);
  }
}

/// A rename changes names shown in lists, budgets and reports.
void refreshCategoryData(WidgetRef ref) {
  ref.invalidate(categoriesProvider);
  ref.invalidate(archivedCategoriesProvider);
  ref.invalidate(transactionsProvider);
  ref.invalidate(budgetSummaryProvider);
  ref.invalidate(monthlyReportProvider);
}
