/// How much linked data a delete will also remove.
///
/// Owner decision (2026-12-20): delete is allowed everywhere in Finance,
/// including for real data, so test data can be cleaned up. Because the
/// foreign keys are ON DELETE RESTRICT, repositories delete the linked
/// rows manually in ONE transaction — and the confirmation dialog must
/// show these counts first, so nothing is ever deleted silently.
class DeleteImpact {
  const DeleteImpact({
    this.transactions = 0,
    this.budgets = 0,
    this.allocations = 0,
    this.remittances = 0,
    this.workReceipts = 0,
    this.recurringRules = 0,
    this.loans = 0,
    this.loanPayments = 0,
    this.cashReconciliations = 0,
    this.bills = 0,
    this.billPayments = 0,
    this.salarySlips = 0,
    this.salaryDeductions = 0,
    this.homeEntries = 0,
  });

  final int transactions;
  final int budgets;

  /// Savings allocation records (set aside / taken out history).
  final int allocations;

  /// Remittance records (money sent home).
  final int remittances;

  /// Work payment records (receipts) whose income sits here.
  final int workReceipts;

  /// Recurring rules (salary, rent, ...) that use this account/category.
  /// Their months go with them; confirmed transactions are counted
  /// under [transactions] when they sit here too.
  final int recurringRules;

  /// Dena-Paona loans whose money moved through this account.
  /// Deleting one also deletes its payments (counted below).
  final int loans;

  /// Dena-Paona part payments that will be deleted: payments made
  /// through this account, plus every payment of a deleted loan.
  final int loanPayments;

  /// Cash milano count records for this account.
  final int cashReconciliations;

  /// Bills that pay from this account / use this category.
  final int bills;

  /// Bill payments that will be deleted: payments from this
  /// account, plus every payment of a deleted bill.
  final int billPayments;

  /// Salary slips whose money landed in this account (or whose
  /// income transaction is in this category).
  final int salarySlips;

  /// Deduction lines of deleted salary slips.
  final int salaryDeductions;

  /// Barir hishab entries linked to remittances being deleted.
  final int homeEntries;

  int get totalLinked =>
      transactions +
      budgets +
      allocations +
      remittances +
      workReceipts +
      recurringRules +
      loans +
      loanPayments +
      cashReconciliations +
      bills +
      billPayments +
      salarySlips +
      salaryDeductions +
      homeEntries;

  bool get hasLinkedData => totalLinked > 0;

  /// Lines for the confirmation dialog, e.g.
  /// "This will also delete 12 transactions and 2 budgets."
  /// Empty when nothing linked will be deleted.
  List<String> get lines {
    final parts = <String>[
      if (transactions > 0)
        '$transactions ${transactions == 1 ? 'transaction' : 'transactions'}',
      if (budgets > 0) '$budgets ${budgets == 1 ? 'budget' : 'budgets'}',
      if (allocations > 0)
        '$allocations savings '
            '${allocations == 1 ? 'record' : 'records'}',
      if (remittances > 0)
        '$remittances ${remittances == 1 ? 'remittance' : 'remittances'}',
      if (workReceipts > 0)
        '$workReceipts work ${workReceipts == 1 ? 'payment' : 'payments'}',
      if (recurringRules > 0)
        '$recurringRules recurring '
            '${recurringRules == 1 ? 'rule' : 'rules'}',
      if (loans > 0) '$loans Dena-Paona ${loans == 1 ? 'loan' : 'loans'}',
      if (loanPayments > 0)
        '$loanPayments loan ${loanPayments == 1 ? 'payment' : 'payments'}',
      if (cashReconciliations > 0)
        '$cashReconciliations Cash milano '
            '${cashReconciliations == 1 ? 'record' : 'records'}',
      if (bills > 0) '$bills ${bills == 1 ? 'bill' : 'bills'}',
      if (billPayments > 0)
        '$billPayments bill ${billPayments == 1 ? 'payment' : 'payments'}',
      if (salarySlips > 0)
        '$salarySlips salary ${salarySlips == 1 ? 'slip' : 'slips'}',
      if (salaryDeductions > 0)
        '$salaryDeductions salary '
            '${salaryDeductions == 1 ? 'deduction' : 'deductions'}',
      if (homeEntries > 0)
        '$homeEntries barir hishab '
            '${homeEntries == 1 ? 'entry' : 'entries'}',
    ];
    if (parts.isEmpty) return const [];
    final joined = parts.length == 1
        ? parts.single
        : '${parts.sublist(0, parts.length - 1).join(', ')} '
              'and ${parts.last}';
    return ['This will also delete $joined.'];
  }
}
