import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/dashboard/presentation/screens/dashboard_screen.dart';
import '../features/finance/domain/account.dart';
import '../features/finance/domain/finance_transaction.dart';
import '../features/finance/presentation/screens/account_form_screen.dart';
import '../features/finance/presentation/screens/budget_form_screen.dart';
import '../features/finance/presentation/screens/budgets_screen.dart';
import '../features/finance/presentation/screens/accounts_screen.dart';
import '../features/finance/presentation/screens/transaction_form_screen.dart';
import '../features/finance/presentation/screens/finance_reports_screen.dart';
import '../features/finance/presentation/screens/transactions_screen.dart';
import '../shared/widgets/app_shell.dart';
import '../shared/widgets/coming_soon_screen.dart';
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
                builder: (context, state) => const AccountsScreen(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.planner,
                builder: (context, state) => const ComingSoonScreen(
                  title: 'Planner',
                  note: 'Tasks and daily planning arrive in Phase 3.',
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.more,
                builder: (context, state) => const ComingSoonScreen(
                  title: 'More',
                  note:
                      'Goals, projects, notes, settings and backup come later.',
                ),
              ),
            ],
          ),
        ],
      ),
      // The screens below sit outside the tabs, so they cover the whole screen.
      // `extra` carries the account being edited (nothing = add a new one).
      GoRoute(
        path: AppRoutes.accountForm,
        builder: (context, state) =>
            AccountFormScreen(account: state.extra as Account?),
      ),
      GoRoute(
        path: AppRoutes.financeReports,
        builder: (context, state) => const FinanceReportsScreen(),
      ),
      GoRoute(
        path: AppRoutes.budgets,
        builder: (context, state) => const BudgetsScreen(),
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
        path: AppRoutes.transactionForm,
        builder: (context, state) => TransactionFormScreen(
          transaction: state.extra as FinanceTransaction?,
        ),
      ),
    ],
  );
});
