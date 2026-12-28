import '../../../core/utils/app_dates.dart';

/// Which way a loan went.
///
/// [gave] is paona: money went out, the other person owes it back.
/// [took] is dena: money came in, it has to be paid back.
enum LoanKind {
  gave('gave'),
  took('took');

  const LoanKind(this.code);

  /// The short name saved in the database.
  final String code;

  static LoanKind fromCode(String code) =>
      LoanKind.values.firstWhere((kind) => kind.code == code);
}

/// One Dena-Paona loan, ready to show.
///
/// Accounting: the principal owns ONE transaction (`loan_out` for
/// [LoanKind.gave], `loan_in` for [LoanKind.took]) and every payment
/// owns one transaction the other way. Those types move the account
/// balance but are never income or expense, so monthly reports,
/// budgets and category totals never count borrowed or lent money.
///
/// [paidMinor] is always calculated from the payments, never stored,
/// so the remaining amount can never disagree with the history.
class Loan {
  const Loan({
    required this.id,
    required this.kind,
    required this.personName,
    required this.amountMinor,
    required this.currencyCode,
    required this.accountId,
    required this.accountName,
    required this.transactionId,
    required this.occurredOn,
    this.dueOn,
    this.note,
    this.paidMinor = 0,
    this.paymentCount = 0,
    this.lastPaymentOn,
  });

  final int id;
  final LoanKind kind;
  final String personName;

  /// The full amount lent or borrowed, in minor units.
  final int amountMinor;

  /// Follows the account the money moved through. Totals are always
  /// grouped by this, never added across currencies.
  final String currencyCode;
  final int accountId;
  final String accountName;
  final int transactionId;

  /// 'YYYY-MM-DD' the money changed hands.
  final String occurredOn;

  /// 'YYYY-MM-DD' it should be settled by, when one was agreed.
  final String? dueOn;
  final String? note;

  /// Sum of all payments so far, in minor units (calculated).
  final int paidMinor;
  final int paymentCount;

  /// 'YYYY-MM-DD' of the most recent payment, when there is one.
  /// For a settled loan this is the day it was settled.
  final String? lastPaymentOn;

  int get remainingMinor => amountMinor - paidMinor;

  bool get isSettled => remainingMinor <= 0;

  bool get hasPayments => paymentCount > 0;

  /// 'YYYY-MM-DD' this loan was settled: the last payment day,
  /// falling back to the loan day when no payment date is recorded.
  String get settledOn => lastPaymentOn ?? occurredOn;

  /// Past the due date and still not settled. [today] is 'YYYY-MM-DD'.
  bool isOverdue(String today) =>
      !isSettled && dueOn != null && dueOn!.compareTo(today) < 0;

  /// Whole days past the due date, 0 when not overdue.
  int overdueDays(String today) =>
      isOverdue(today) ? AppDates.daysBetween(dueOn!, today) : 0;

  /// 0..1 of the principal already settled, for the progress bar.
  double get settledFraction =>
      amountMinor <= 0 ? 1 : (paidMinor / amountMinor).clamp(0, 1);
}

/// Open (unsettled) loans, in the order given. These are the main
/// Dena-Paona screen: only an open loan can receive a payment.
List<Loan> openLoans(List<Loan> loans) => [
  for (final loan in loans)
    if (!loan.isSettled) loan,
];

/// Open loans in the order the Add Payment dropdown offers them:
/// most overdue first, then the nearest due date, then loans with
/// no due date, then by person name. The first one is preselected,
/// so the payment that is most urgent is one tap away.
List<Loan> openLoansForPayment(List<Loan> loans, String today) {
  final open = openLoans(loans);
  open.sort((a, b) {
    final overdue = b.overdueDays(today).compareTo(a.overdueDays(today));
    if (overdue != 0) return overdue;
    if (a.dueOn == null && b.dueOn != null) return 1;
    if (a.dueOn != null && b.dueOn == null) return -1;
    if (a.dueOn != null && b.dueOn != null) {
      final byDue = a.dueOn!.compareTo(b.dueOn!);
      if (byDue != 0) return byDue;
    }
    final byPerson = a.personName.toLowerCase().compareTo(
      b.personName.toLowerCase(),
    );
    if (byPerson != 0) return byPerson;
    return a.id.compareTo(b.id);
  });
  return open;
}

/// Settled loans, most recently settled first. These live on the
/// separate Settled screen, so the main screen stays fresh.
List<Loan> settledLoans(List<Loan> loans) {
  final settled = [
    for (final loan in loans)
      if (loan.isSettled) loan,
  ];
  settled.sort((a, b) {
    final bySettledOn = b.settledOn.compareTo(a.settledOn);
    if (bySettledOn != 0) return bySettledOn;
    return b.id.compareTo(a.id);
  });
  return settled;
}

/// Date choices on the Settled screen, matched against the day
/// each loan was settled ([Loan.settledOn]).
enum SettledDateFilter { allTime, thisMonth, lastMonth, custom }

/// Settled loans matching the Settled screen's filters, most
/// recently settled first.
///
/// [query] matches part of the person name, ignoring upper/lower
/// case and surrounding spaces. [kind] keeps only paona or dena.
/// [dateFilter] keeps loans settled this month, last month, or in
/// the inclusive [customStart]..[customEnd] range ('YYYY-MM-DD';
/// a missing end means that side is open). [today] is 'YYYY-MM-DD'.
List<Loan> filterSettledLoans(
  List<Loan> loans, {
  String query = '',
  LoanKind? kind,
  SettledDateFilter dateFilter = SettledDateFilter.allTime,
  required String today,
  String? customStart,
  String? customEnd,
}) {
  final needle = query.trim().toLowerCase();
  // 'YYYY-MM' prefixes: string compare is date compare here.
  final thisMonth = today.substring(0, 7);
  final year = int.parse(today.substring(0, 4));
  final month = int.parse(today.substring(5, 7));
  final lastMonthDate = DateTime(year, month - 1);
  final lastMonth =
      '${lastMonthDate.year.toString().padLeft(4, '0')}-'
      '${lastMonthDate.month.toString().padLeft(2, '0')}';
  bool dateMatches(Loan loan) => switch (dateFilter) {
    SettledDateFilter.allTime => true,
    SettledDateFilter.thisMonth => loan.settledOn.startsWith(thisMonth),
    SettledDateFilter.lastMonth => loan.settledOn.startsWith(lastMonth),
    SettledDateFilter.custom =>
      (customStart == null || loan.settledOn.compareTo(customStart) >= 0) &&
          (customEnd == null || loan.settledOn.compareTo(customEnd) <= 0),
  };
  return [
    for (final loan in settledLoans(loans))
      if ((kind == null || loan.kind == kind) &&
          (needle.isEmpty || loan.personName.toLowerCase().contains(needle)) &&
          dateMatches(loan))
        loan,
  ];
}

/// One part payment against a loan. Its transaction moves the money
/// back the other way (repayment received = `loan_in`, repayment
/// made = `loan_out`).
class LoanPayment {
  const LoanPayment({
    required this.id,
    required this.loanId,
    required this.amountMinor,
    required this.accountId,
    required this.accountName,
    required this.transactionId,
    required this.paidOn,
    this.note,
  });

  final int id;
  final int loanId;
  final int amountMinor;
  final int accountId;
  final String accountName;
  final int transactionId;

  /// 'YYYY-MM-DD' this part was paid.
  final String paidOn;
  final String? note;
}

/// A loan together with its payment history, for the detail screen.
class LoanDetail {
  const LoanDetail({required this.loan, required this.payments});

  final Loan loan;
  final List<LoanPayment> payments;
}

/// Open (unsettled) totals for one currency. QAR and BDT are never
/// added together, so there is one of these per currency in use.
class LoanCurrencyTotals {
  const LoanCurrencyTotals({
    required this.currencyCode,
    required this.paonaRemainingMinor,
    required this.denaRemainingMinor,
    required this.overdueCount,
  });

  final String currencyCode;

  /// Still to receive (gave, not settled).
  final int paonaRemainingMinor;

  /// Still to pay back (took, not settled).
  final int denaRemainingMinor;
  final int overdueCount;
}

/// Open remaining for one person, one kind, one currency.
class LoanPersonTotal {
  const LoanPersonTotal({
    required this.personName,
    required this.kind,
    required this.currencyCode,
    required this.remainingMinor,
    required this.loanCount,
  });

  final String personName;
  final LoanKind kind;
  final String currencyCode;
  final int remainingMinor;
  final int loanCount;
}

/// Totals for the Dena-Paona screen, calculated from the loans
/// themselves so they can never disagree with the list below them.
class LoanSummary {
  const LoanSummary({required this.byCurrency, required this.byPerson});

  final List<LoanCurrencyTotals> byCurrency;
  final List<LoanPersonTotal> byPerson;

  static LoanSummary from(List<Loan> loans, String today) {
    final currencies = <String, ({int paona, int dena, int overdue})>{};
    final persons = <String, LoanPersonTotal>{};
    for (final loan in loans) {
      if (loan.isSettled) continue;
      final current =
          currencies[loan.currencyCode] ?? (paona: 0, dena: 0, overdue: 0);
      currencies[loan.currencyCode] = (
        paona:
            current.paona +
            (loan.kind == LoanKind.gave ? loan.remainingMinor : 0),
        dena:
            current.dena +
            (loan.kind == LoanKind.took ? loan.remainingMinor : 0),
        overdue: current.overdue + (loan.isOverdue(today) ? 1 : 0),
      );
      // Person names ignore upper/lower case, like account names.
      final key =
          '${loan.kind.code}|${loan.currencyCode}|'
          '${loan.personName.trim().toLowerCase()}';
      final person = persons[key];
      persons[key] = LoanPersonTotal(
        personName: person?.personName ?? loan.personName.trim(),
        kind: loan.kind,
        currencyCode: loan.currencyCode,
        remainingMinor: (person?.remainingMinor ?? 0) + loan.remainingMinor,
        loanCount: (person?.loanCount ?? 0) + 1,
      );
    }
    final byCurrency = [
      for (final entry in currencies.entries)
        LoanCurrencyTotals(
          currencyCode: entry.key,
          paonaRemainingMinor: entry.value.paona,
          denaRemainingMinor: entry.value.dena,
          overdueCount: entry.value.overdue,
        ),
    ]..sort((a, b) => a.currencyCode.compareTo(b.currencyCode));
    final byPerson = persons.values.toList()
      ..sort((a, b) {
        final kind = a.kind.index.compareTo(b.kind.index);
        if (kind != 0) return kind;
        return b.remainingMinor.compareTo(a.remainingMinor);
      });
    return LoanSummary(byCurrency: byCurrency, byPerson: byPerson);
  }
}
