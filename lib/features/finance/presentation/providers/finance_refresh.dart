import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../dashboard/presentation/providers/database_status_provider.dart';
import 'account_provider.dart';
import 'bill_provider.dart';
import 'budget_provider.dart';
import 'cash_reconciliation_provider.dart';
import 'category_provider.dart';
import 'home_ledger_provider.dart';
import 'loan_provider.dart';
import 'monthly_report_provider.dart';
import 'remittance_provider.dart';
import 'savings_provider.dart';
import 'transaction_provider.dart';

/// Reloads every Finance list, balance and report.
///
/// Call after a delete, archive or unarchive: deleting an account or a
/// category also deletes transactions and remittances, so balances,
/// budgets, the monthly report,
/// savings and the dashboard counts can all change at once.
void refreshAllFinanceData(WidgetRef ref) {
  ref.invalidate(accountsProvider);
  ref.invalidate(archivedAccountsProvider);
  ref.invalidate(categoriesProvider);
  ref.invalidate(archivedCategoriesProvider);
  ref.invalidate(transactionsProvider);
  ref.invalidate(budgetSummaryProvider);
  ref.invalidate(monthlyReportProvider);
  ref.invalidate(remittancesProvider);
  ref.invalidate(pastReceiversProvider);
  // Editing/deleting a remittance syncs or removes its linked
  // barir hishab entry; deleting an account/category can too.
  ref.invalidate(homeLedgerOverviewProvider);
  ref.invalidate(cashMilanoAccountsProvider);
  ref.invalidate(cashHistoryProvider);
  ref.invalidate(loansProvider);
  ref.invalidate(loanDetailProvider);
  ref.invalidate(pastPersonsProvider);
  // Deleting an account/category also deletes bills and their
  // payments, so the calendar and its reminders follow.
  ref.invalidate(billsOverviewProvider);
  ref.invalidate(billDetailProvider);
  syncBillReminders(ref.read(billReminderServiceProvider));
  ref.invalidate(databaseStatusProvider);
  // Also reloads savings goals (active + archived), the goal detail,
  // accounts and the daily reminders.
  invalidateSavingsData(ref);
}
