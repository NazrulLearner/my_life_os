import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/error_text.dart';
import '../../data/category_repository.dart';
import '../../domain/category.dart';
import '../../domain/transaction_type.dart';
import '../providers/budget_provider.dart';
import '../providers/category_provider.dart';
import '../providers/finance_report_provider.dart';
import '../providers/transaction_provider.dart';
import '../widgets/category_name_dialog.dart';

/// Lists the categories of ONE type (Income or Expense) so they can be
/// renamed or added to. Categories cannot be deleted.
class CategoryManageScreen extends ConsumerWidget {
  const CategoryManageScreen({super.key, required this.kind});

  final TransactionType kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categories = ref.watch(categoriesProvider);

    return Scaffold(
      appBar: AppBar(title: Text('${kind.label} categories')),
      body: categories.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  ErrorText.friendly(error, action: 'load categories'),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  onPressed: () => ref.invalidate(categoriesProvider),
                  child: const Text('Try again'),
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
                  'Rename a category any time. Old transactions and reports '
                  'keep their link and show the new name. Categories cannot '
                  'be deleted.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              for (final category in list)
                ListTile(
                  title: Text(category.name),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _rename(context, ref, category),
                ),
            ],
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => addCategory(context, ref, kind),
        icon: const Icon(Icons.add),
        label: const Text('New category'),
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
      title: 'Rename category',
      initialName: category.name,
      submit: (name) => _guard(
        () => repository.renameCategory(id: category.id, name: name),
        'rename the category',
      ),
    );
    if (saved == true) refreshCategoryData(ref);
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
    title: 'New ${kind.label.toLowerCase()} category',
    actionLabel: 'Add',
    submit: (name) => _guard(() async {
      created = await repository.addCategory(kind: kind, name: name);
    }, 'add the category'),
  );
  if (saved == true && created != null) {
    refreshCategoryData(ref);
    return created;
  }
  return null;
}

/// Runs a save and turns a failure into a message for the dialog.
Future<String?> _guard(Future<void> Function() action, String what) async {
  try {
    await action();
    return null;
  } on InvalidCategoryException catch (error) {
    return error.message;
  } catch (error) {
    return ErrorText.friendly(error, action: what);
  }
}

/// A rename changes names shown in lists, budgets and reports.
void refreshCategoryData(WidgetRef ref) {
  ref.invalidate(categoriesProvider);
  ref.invalidate(transactionsProvider);
  ref.invalidate(budgetSummaryProvider);
  ref.invalidate(financeReportProvider);
}
