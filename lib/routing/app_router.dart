import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/app_lock/presentation/screens/app_lock_settings_screen.dart';
import '../features/backup/presentation/screens/backup_screen.dart';
import '../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../features/finance/domain/account.dart';
import '../features/finance/domain/finance_transaction.dart';
import '../features/finance/domain/loan.dart';
import '../features/finance/domain/remittance.dart';
import '../features/finance/domain/transaction_type.dart';
import '../features/finance/domain/bill.dart';
import '../features/finance/domain/home_ledger.dart';
import '../features/finance/presentation/screens/barir_hishab_screen.dart';
import '../features/finance/presentation/screens/home_entry_form_screen.dart';
import '../features/finance/presentation/screens/bill_detail_screen.dart';
import '../features/finance/presentation/screens/bill_form_screen.dart';
import '../features/finance/presentation/screens/bills_screen.dart';
import '../features/finance/presentation/screens/cash_milano_screen.dart';
import '../features/finance/presentation/screens/category_manage_screen.dart';
import '../features/finance/presentation/screens/account_form_screen.dart';
import '../features/finance/presentation/screens/budget_form_screen.dart';
import '../features/finance/presentation/screens/budgets_screen.dart';
import '../features/finance/presentation/screens/savings_allocation_form_screen.dart';
import '../features/finance/presentation/screens/savings_goal_detail_screen.dart';
import '../features/finance/presentation/screens/savings_goal_form_screen.dart';
import '../features/finance/presentation/screens/savings_goals_screen.dart';
import '../features/finance/domain/savings_goal.dart';
import '../features/finance/presentation/screens/accounts_screen.dart';
import '../features/finance/presentation/screens/finance_dashboard_screen.dart';
import '../features/finance/presentation/screens/transaction_form_screen.dart';
import '../features/finance/presentation/screens/monthly_report_screen.dart';
import '../features/finance/presentation/screens/loan_detail_screen.dart';
import '../features/finance/presentation/screens/loan_form_screen.dart';
import '../features/finance/presentation/screens/loans_screen.dart';
import '../features/finance/presentation/screens/settled_loans_screen.dart';
import '../features/finance/presentation/screens/remittance_form_screen.dart';
import '../features/finance/presentation/screens/remittances_screen.dart';
import '../features/finance/presentation/screens/transactions_screen.dart';
import '../features/planner/domain/task.dart';
import '../features/recurring/domain/recurring.dart';
import '../features/recurring/presentation/screens/recurring_rule_form_screen.dart';
import '../features/recurring/presentation/screens/recurring_screen.dart';
import '../features/planner/presentation/screens/planner_screen.dart';
import '../features/planner/presentation/screens/task_form_screen.dart';
import '../features/documents/domain/life_document.dart';
import '../features/documents/presentation/screens/document_detail_screen.dart';
import '../features/documents/presentation/screens/document_form_screen.dart';
import '../features/documents/presentation/screens/documents_screen.dart';
import '../features/settings/presentation/screens/more_screen.dart';
import '../features/work/domain/salary_slip.dart';
import '../features/work/domain/work_entry.dart';
import '../features/work/domain/work_job.dart';
import '../features/work/presentation/screens/duty_slip_export_screen.dart';
import '../features/work/presentation/screens/salary_slip_detail_screen.dart';
import '../features/work/presentation/screens/salary_slip_form_screen.dart';
import '../features/work/presentation/screens/salary_slips_screen.dart';
import '../features/work/presentation/screens/work_entry_form_screen.dart';
import '../features/work/presentation/screens/work_job_detail_screen.dart';
import '../features/work/presentation/screens/work_job_form_screen.dart';
import '../features/work/presentation/screens/work_screen.dart';
import '../features/settings/presentation/screens/savings_reminder_settings_screen.dart';
import '../features/settings/presentation/screens/settings_screen.dart';
import '../shared/widgets/app_shell.dart';
import 'app_routes.dart';

/// The app's navigation map. Each "branch" is one bottom-bar tab and
/// remembers its own screen when you switch between tabs.
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: AppRoutes.dashboard,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.dashboard,
                builder: (context, state) => const DashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.finance,
                builder: (context, state) => const FinanceDashboardScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.planner,
                builder: (context, state) => const PlannerScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.more,
                builder: (context, state) => const MoreScreen(),
              ),
            ],
          ),
        ],
      ),
      // The screens below sit outside the tabs, so they cover the whole screen.
      // `extra` carries the account being edited (nothing = add a new one).
      GoRoute(
        path: AppRoutes.categoryManage,
        builder: (context, state) =>
            CategoryManageScreen(kind: state.extra as TransactionType),
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (context, state) => const SettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.savingsReminderSettings,
        builder: (context, state) => const SavingsReminderSettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.appLock,
        builder: (context, state) => const AppLockSettingsScreen(),
      ),
      GoRoute(
        path: AppRoutes.backup,
        builder: (context, state) => const BackupScreen(),
      ),
      GoRoute(
        path: AppRoutes.accounts,
        builder: (context, state) => const AccountsScreen(),
      ),
      GoRoute(
        path: AppRoutes.accountForm,
        builder: (context, state) =>
            AccountFormScreen(account: state.extra as Account?),
      ),
      GoRoute(
        path: AppRoutes.monthlyReport,
        builder: (context, state) => const MonthlyReportScreen(),
      ),
      GoRoute(
        path: AppRoutes.budgets,
        builder: (context, state) => const BudgetsScreen(),
      ),
      GoRoute(
        path: AppRoutes.savingsGoals,
        builder: (context, state) => const SavingsGoalsScreen(),
      ),
      GoRoute(
        path: AppRoutes.savingsGoalDetail,
        builder: (context, state) =>
            SavingsGoalDetailScreen(goalId: state.extra as int),
      ),
      GoRoute(
        path: AppRoutes.savingsGoalForm,
        builder: (context, state) =>
            SavingsGoalFormScreen(goal: state.extra as SavingsGoal?),
      ),
      GoRoute(
        path: AppRoutes.savingsAllocationForm,
        builder: (context, state) => SavingsAllocationFormScreen(
          args: state.extra as AllocationFormArgs,
        ),
      ),
      GoRoute(
        path: AppRoutes.budgetForm,
        builder: (context, state) =>
            BudgetFormScreen(args: state.extra as BudgetFormArgs),
      ),
      GoRoute(
        path: AppRoutes.transactions,
        builder: (context, state) => const TransactionsScreen(),
      ),
      GoRoute(
        path: AppRoutes.remittances,
        builder: (context, state) => const RemittancesScreen(),
      ),
      GoRoute(
        path: AppRoutes.remittanceForm,
        // `extra` is the remittance being edited (nothing = add a new one).
        builder: (context, state) =>
            RemittanceFormScreen(remittance: state.extra as Remittance?),
      ),
      GoRoute(
        path: AppRoutes.loans,
        builder: (context, state) => const LoansScreen(),
      ),
      GoRoute(
        path: AppRoutes.settledLoans,
        builder: (context, state) => const SettledLoansScreen(),
      ),
      GoRoute(
        path: AppRoutes.loanDetail,
        // `extra` is the loan id.
        builder: (context, state) =>
            LoanDetailScreen(loanId: state.extra as int),
      ),
      GoRoute(
        path: AppRoutes.loanForm,
        // `extra` is the loan being edited, or the kind to start a
        // new one with, or nothing.
        builder: (context, state) {
          final extra = state.extra;
          return LoanFormScreen(
            loan: extra is Loan ? extra : null,
            initialKind: extra is LoanKind ? extra : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.cashMilano,
        builder: (context, state) => const CashMilanoScreen(),
      ),
      GoRoute(
        path: AppRoutes.barirHishab,
        builder: (context, state) => const BarirHishabScreen(),
      ),
      GoRoute(
        path: AppRoutes.homeEntryForm,
        // `extra` is the entry being edited, or the kind to
        // start a new one with, or nothing.
        builder: (context, state) {
          final extra = state.extra;
          return HomeEntryFormScreen(
            entry: extra is HomeEntry ? extra : null,
            initialKind: extra is HomeEntryKind ? extra : null,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.bills,
        builder: (context, state) => const BillsScreen(),
      ),
      GoRoute(
        path: AppRoutes.billDetail,
        // `extra` is the bill id.
        builder: (context, state) =>
            BillDetailScreen(billId: state.extra as int),
      ),
      GoRoute(
        path: AppRoutes.billForm,
        // `extra` is the bill being edited (nothing = add).
        builder: (context, state) => BillFormScreen(bill: state.extra as Bill?),
      ),
      GoRoute(
        path: AppRoutes.documents,
        builder: (context, state) => const DocumentsScreen(),
      ),
      GoRoute(
        path: AppRoutes.documentDetail,
        // `extra` is the document id.
        builder: (context, state) =>
            DocumentDetailScreen(documentId: state.extra as int),
      ),
      GoRoute(
        path: AppRoutes.documentForm,
        // `extra` is the document being edited (nothing = add).
        builder: (context, state) =>
            DocumentFormScreen(document: state.extra as LifeDocument?),
      ),
      GoRoute(
        path: AppRoutes.taskForm,
        // `extra` is the task being edited (nothing = add a new one).
        builder: (context, state) =>
            TaskFormScreen(task: state.extra as PlannerTask?),
      ),
      GoRoute(
        path: AppRoutes.recurring,
        builder: (context, state) => const RecurringScreen(),
      ),
      GoRoute(
        path: AppRoutes.recurringRuleForm,
        // `extra` is the rule being edited (nothing = add a new one).
        builder: (context, state) =>
            RecurringRuleFormScreen(rule: state.extra as RecurringRule?),
      ),
      GoRoute(
        path: AppRoutes.work,
        builder: (context, state) => const WorkScreen(),
      ),
      GoRoute(
        path: AppRoutes.workEntryForm,
        // `extra` is (entry: entry being edited, kind: starting kind).
        builder: (context, state) {
          final extra = state.extra as ({WorkEntry? entry, WorkKind? kind})?;
          return WorkEntryFormScreen(
            entry: extra?.entry,
            initialKind: extra?.kind,
          );
        },
      ),
      GoRoute(
        path: AppRoutes.workJobForm,
        // `extra` is the job being edited (nothing = add a new one).
        builder: (context, state) =>
            WorkJobFormScreen(job: state.extra as WorkJob?),
      ),
      GoRoute(
        path: AppRoutes.workSlipExport,
        // `extra` is a job to preselect (nothing = all work).
        builder: (context, state) =>
            DutySlipExportScreen(initialJob: state.extra as WorkJob?),
      ),
      GoRoute(
        path: AppRoutes.workJobDetail,
        builder: (context, state) =>
            WorkJobDetailScreen(job: state.extra as WorkJob),
      ),
      GoRoute(
        path: AppRoutes.salarySlips,
        builder: (context, state) => const SalarySlipsScreen(),
      ),
      GoRoute(
        path: AppRoutes.salarySlipDetail,
        // `extra` is the slip id.
        builder: (context, state) =>
            SalarySlipDetailScreen(slipId: state.extra as int),
      ),
      GoRoute(
        path: AppRoutes.salarySlipForm,
        // `extra` is the slip being edited (nothing = add).
        builder: (context, state) =>
            SalarySlipFormScreen(slip: state.extra as SalarySlip?),
      ),
      GoRoute(
        path: AppRoutes.transactionForm,
        // `extra` is a transaction to edit, or the type to start a new one
        // with (Income / Expense / Transfer), or nothing.
        builder: (context, state) {
          final extra = state.extra;
          return TransactionFormScreen(
            transaction: extra is FinanceTransaction ? extra : null,
            initialType: extra is TransactionType ? extra : null,
          );
        },
      ),
    ],
  );
});
