/// All screen addresses in one place, so we never mistype them.
class AppRoutes {
  AppRoutes._();

  static const String dashboard = '/';
  static const String finance = '/finance';

  /// The accounts list. It opens on top of the Finance Dashboard.
  static const String accounts = '/finance/accounts';
  static const String planner = '/planner';
  static const String more = '/more';

  /// Add / edit account form. It opens on top of the bottom tabs.
  static const String accountForm = '/finance/account-form';

  /// Transaction list and the add-transaction form (also on top of the tabs).
  static const String transactions = '/finance/transactions';

  /// Month-end report: the whole month in one place, share + CSV.
  static const String monthlyReport = '/finance/monthly-report';
  static const String transactionForm = '/finance/transaction-form';

  /// Monthly budgets and the add / edit budget form.
  static const String budgets = '/finance/budgets';
  static const String budgetForm = '/finance/budget-form';

  /// Savings goals, a goal's detail, and the goal / allocation forms.
  static const String savingsGoals = '/finance/savings-goals';
  static const String savingsGoalDetail = '/finance/savings-goal';
  static const String savingsGoalForm = '/finance/savings-goal-form';
  static const String savingsAllocationForm =
      '/finance/savings-allocation-form';

  /// Settings, and Settings > Notifications > Savings reminders.
  static const String settings = '/settings';
  static const String savingsReminderSettings = '/settings/savings-reminders';

  /// Export / restore a backup file of all data.
  static const String backup = '/settings/backup';

  /// PIN + fingerprint app lock settings.
  static const String appLock = '/settings/app-lock';

  /// Remittances sent home, and the add / edit remittance form.
  static const String remittances = '/finance/remittances';
  static const String remittanceForm = '/finance/remittance-form';

  /// Dena-Paona: loans given/taken, one loan's detail with its
  /// payments, and the add / edit loan form.
  static const String loans = '/finance/dena-paona';

  /// Settled (finished) loans, behind the check icon on the
  /// Dena-Paona page, with name/date filters.
  static const String settledLoans = '/finance/dena-paona/settled';
  static const String loanDetail = '/finance/dena-paona/loan';
  static const String loanForm = '/finance/dena-paona/form';

  /// Cash milano: count cash per account, record or adjust.
  static const String cashMilano = '/finance/cash-milano';

  /// Barir hishab: the separate home (BDT) book, month by
  /// month, and its add / edit entry form.
  static const String barirHishab = '/finance/barir-hishab';
  static const String homeEntryForm = '/finance/barir-hishab/form';

  /// Bill calendar: dues by month, one bill's detail with its
  /// payment history, and the add / edit bill form.
  static const String bills = '/finance/bill-calendar';
  static const String billDetail = '/finance/bill-calendar/bill';
  static const String billForm = '/finance/bill-calendar/form';

  /// Documents: QID/passport expiry tracker, one document's
  /// detail with renewal history, and the add / edit form.
  static const String documents = '/more/documents';
  static const String documentDetail = '/more/documents/document';
  static const String documentForm = '/more/documents/form';

  /// Rename / add the categories of one type (Income or Expense).
  static const String categoryManage = '/finance/categories';

  /// Add / edit a planner task. It opens on top of the bottom tabs.
  static const String taskForm = '/planner/task-form';

  /// Recurring income/expense (ask first), and the add / edit rule form.
  static const String recurring = '/finance/recurring';
  static const String recurringRuleForm = '/finance/recurring/rule-form';

  /// Work: duty days and extra jobs, and the add / edit form.
  /// Opens on top of the bottom tabs (Dashboard and Finance link here).
  static const String work = '/work';
  static const String workEntryForm = '/work/entry-form';

  /// Add / edit a job profile, and one job's detail/summary.
  static const String workJobForm = '/work/job-form';
  static const String workJobDetail = '/work/job';

  /// Duty-slip export: choose job, month and a named format.
  static const String workSlipExport = '/work/slip-export';

  /// Salary slips: history by year, one slip's detail, add/edit form.
  static const String salarySlips = '/work/salary-slips';
  static const String salarySlipDetail = '/work/salary-slips/slip';
  static const String salarySlipForm = '/work/salary-slips/form';
}
