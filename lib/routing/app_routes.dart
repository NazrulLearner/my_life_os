/// All screen addresses in one place, so we never mistype them.
class AppRoutes {
  AppRoutes._();

  static const String dashboard = '/';
  static const String finance = '/finance';
  static const String planner = '/planner';
  static const String more = '/more';

  /// Add / edit account form. It opens on top of the bottom tabs.
  static const String accountForm = '/finance/account-form';

  /// Transaction list and the add-transaction form (also on top of the tabs).
  static const String transactions = '/finance/transactions';
  static const String financeReports = '/finance/reports';
  static const String transactionForm = '/finance/transaction-form';

  /// Monthly budgets and the add / edit budget form.
  static const String budgets = '/finance/budgets';
  static const String budgetForm = '/finance/budget-form';
}
