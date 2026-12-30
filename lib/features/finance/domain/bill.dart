import '../../../core/utils/app_dates.dart';

/// Bill calendar: rent, internet, mobile and the other regular
/// bills, tracked by DUE DATE.
///
/// How this differs from Recurring: a recurring rule asks first
/// and then posts a suggested income/expense for the month; a
/// bill is a due-date tracker. Its amount may vary (electricity),
/// it can be weekly or yearly, overdue bills stay visible until
/// paid, and "Mark paid" is the one action that creates the
/// expense. The same rent must live in ONE of the two places,
/// never both, or it would be counted twice.
///
/// Accounting: a bill by itself moves no money. Marking a period
/// paid creates exactly ONE expense transaction (the bill's
/// category) plus one bill_payments row, in one database
/// transaction, and UNIQUE(bill_id, period_key) makes paying the
/// same period twice impossible. Deleting a payment deletes its
/// expense, reversing the balance exactly. Editing a bill never
/// touches past payments: each payment keeps its own amount,
/// account, due date and period.
///
/// Everything about "when is it due / overdue / paid" is DERIVED
/// here from the anchor date, the frequency and the payments,
/// never stored, so it can never go stale.

/// How often a bill comes due. [anchorDate] is the first due date.
enum BillFrequency {
  monthly('monthly', 'Monthly'),
  weekly('weekly', 'Weekly'),
  yearly('yearly', 'Yearly');

  const BillFrequency(this.code, this.labelEn);

  /// Stored in bills.frequency.
  final String code;

  /// English label (screens translate with tr()).
  final String labelEn;

  static BillFrequency fromCode(String code) {
    for (final frequency in values) {
      if (frequency.code == code) return frequency;
    }
    return BillFrequency.monthly;
  }
}

/// One saved bill. The currency is the currency of its account:
/// the expected amount only makes sense in that currency, and a
/// payment must come from an account of the same currency.
class Bill {
  const Bill({
    required this.id,
    required this.name,
    required this.isVariable,
    required this.accountId,
    required this.accountName,
    required this.currencyCode,
    required this.categoryId,
    required this.categoryName,
    required this.frequency,
    required this.anchorDate,
    required this.remindDaysBefore,
    required this.isActive,
    this.amountMinor,
    this.note,
    this.paymentCount = 0,
    this.lastPaidOn,
  });

  final int id;
  final String name;

  /// Fixed amount, or the estimate for a variable bill. Null only
  /// for a variable bill with no estimate.
  final int? amountMinor;

  /// True when the real amount changes each time (electricity):
  /// [amountMinor] is then only an estimate, and Mark paid asks
  /// for the actual amount.
  final bool isVariable;
  final int accountId;
  final String accountName;
  final String currencyCode;

  /// The expense category every payment of this bill posts to.
  final int categoryId;
  final String categoryName;
  final BillFrequency frequency;

  /// 'YYYY-MM-DD', the first due date. Occurrences before it do
  /// not exist.
  final String anchorDate;

  /// Remind this many days before the due date (0-30).
  final int remindDaysBefore;

  /// Inactive bills have no future dues and no reminders; their
  /// payment history stays.
  final bool isActive;
  final String? note;

  /// How many periods have been paid (derived, never stored).
  final int paymentCount;

  /// 'YYYY-MM-DD' of the latest payment, or null.
  final String? lastPaidOn;

  bool get hasPayments => paymentCount > 0;

  /// What one period is expected to cost, or null when the bill
  /// is variable with no estimate.
  int? get expectedMinor => amountMinor;
}

/// One paid period of a bill. It owns exactly one expense
/// transaction ([transactionId]); deleting the payment deletes
/// that expense too.
class BillPayment {
  const BillPayment({
    required this.id,
    required this.billId,
    required this.periodKey,
    required this.dueOn,
    required this.amountMinor,
    required this.accountId,
    required this.accountName,
    required this.transactionId,
    required this.paidOn,
    this.note,
  });

  final int id;
  final int billId;

  /// Monthly 'YYYY-MM', yearly 'YYYY', weekly the due date.
  final String periodKey;

  /// 'YYYY-MM-DD' this payment was due.
  final String dueOn;

  /// The actual amount paid (may differ from the estimate).
  final int amountMinor;
  final int accountId;
  final String accountName;
  final int transactionId;

  /// 'YYYY-MM-DD' the money really went out.
  final String paidOn;
  final String? note;
}

/// One bill with its payment history (newest due first).
class BillDetail {
  const BillDetail({required this.bill, required this.payments});

  final Bill bill;
  final List<BillPayment> payments;
}

/// All bills and all their payments, loaded together: the
/// calendar, the summary and the reminders all derive from this.
class BillOverview {
  const BillOverview({required this.bills, required this.payments});

  final List<Bill> bills;
  final List<BillPayment> payments;

  /// Payments of one bill, keyed by period, for quick lookup.
  Map<String, BillPayment> paymentsByPeriod(int billId) => {
    for (final payment in payments)
      if (payment.billId == billId) payment.periodKey: payment,
  };
}

/// Where one due date of one bill stands today.
enum BillOccurrenceState {
  /// Paid (a payment row exists for the period).
  paid,

  /// Due date passed, unpaid, bill active.
  overdue,

  /// Due today, unpaid.
  dueToday,

  /// Due in the future, unpaid.
  upcoming,
}

/// One due date of one bill, with its payment when paid.
class BillOccurrence {
  const BillOccurrence({
    required this.bill,
    required this.dueOn,
    required this.periodKey,
    this.payment,
  });

  final Bill bill;

  /// 'YYYY-MM-DD'.
  final String dueOn;
  final String periodKey;
  final BillPayment? payment;

  bool get isPaid => payment != null;

  BillOccurrenceState stateOn(String today) {
    if (isPaid) return BillOccurrenceState.paid;
    final byToday = dueOn.compareTo(today);
    if (byToday < 0) return BillOccurrenceState.overdue;
    if (byToday == 0) return BillOccurrenceState.dueToday;
    return BillOccurrenceState.upcoming;
  }

  /// Overdue means: due date passed, unpaid AND the bill is
  /// still active. Deactivating a bill stops its overdue dues.
  bool isOverdueOn(String today) =>
      bill.isActive && stateOn(today) == BillOccurrenceState.overdue;

  /// Whole days past the due date (0 when not overdue).
  int overdueDaysOn(String today) =>
      isOverdueOn(today) ? AppDates.daysBetween(dueOn, today) : 0;

  /// What this period costs for totals: the actual amount when
  /// paid, else the fixed/estimate amount, else null (variable
  /// with no estimate — counted separately, never guessed).
  int? get totalMinor => payment?.amountMinor ?? bill.expectedMinor;
}

/// The period key of a due date: monthly 'YYYY-MM', yearly
/// 'YYYY', weekly the due date itself. This is what makes one
/// payment per period enforceable, and it must match the backup
/// cross-check exactly.
String billPeriodKey(BillFrequency frequency, String dueOn) =>
    switch (frequency) {
      BillFrequency.monthly => dueOn.substring(0, 7),
      BillFrequency.yearly => dueOn.substring(0, 4),
      BillFrequency.weekly => dueOn,
    };

int _daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

String _dbDate(int year, int month, int day) =>
    AppDates.toDb(DateTime(year, month, day));

/// Every due date of a bill between [start] and [end] (both
/// 'YYYY-MM-DD', inclusive), oldest first. Occurrences before
/// the anchor date do not exist.
///
/// Monthly clamps at month end: an anchor on the 31st is due
/// Feb 28/29, then back to Mar 31 — the anchor day is remembered,
/// not the clamped day. Yearly does the same for Feb 29. Weekly
/// is every 7 days from the anchor.
List<String> billDueDatesBetween({
  required BillFrequency frequency,
  required String anchorDate,
  required String start,
  required String end,
}) {
  if (end.compareTo(anchorDate) < 0 || end.compareTo(start) < 0) {
    return const [];
  }
  final from = start.compareTo(anchorDate) < 0 ? anchorDate : start;
  final anchor = AppDates.fromDb(anchorDate);
  final dates = <String>[];
  switch (frequency) {
    case BillFrequency.monthly:
      var year = anchor.year;
      var month = anchor.month;
      final endDate = AppDates.fromDb(end);
      // Walk month by month from the anchor; the due day clamps
      // to the month's last day but the anchor day itself is
      // never forgotten.
      while (year < endDate.year ||
          (year == endDate.year && month <= endDate.month)) {
        final day = anchor.day <= _daysInMonth(year, month)
            ? anchor.day
            : _daysInMonth(year, month);
        final due = _dbDate(year, month, day);
        if (due.compareTo(from) >= 0 && due.compareTo(end) <= 0) {
          dates.add(due);
        }
        month++;
        if (month > 12) {
          month = 1;
          year++;
        }
      }
    case BillFrequency.yearly:
      final endYear = AppDates.fromDb(end).year;
      for (var year = anchor.year; year <= endYear; year++) {
        final lastDay = _daysInMonth(year, anchor.month);
        final day = anchor.day <= lastDay ? anchor.day : lastDay;
        final due = _dbDate(year, anchor.month, day);
        if (due.compareTo(from) >= 0 && due.compareTo(end) <= 0) {
          dates.add(due);
        }
      }
    case BillFrequency.weekly:
      // First due date on/after `from`: anchor + 7k.
      final gap = AppDates.daysBetween(anchorDate, from);
      final firstK = gap <= 0 ? 0 : (gap + 6) ~/ 7;
      var due = AppDates.addDays(anchorDate, firstK * 7);
      while (due.compareTo(end) <= 0) {
        dates.add(due);
        due = AppDates.addDays(due, 7);
      }
  }
  return dates;
}

/// True when [dueOn] is a real due date of this bill (on/after
/// the anchor and on its rhythm). Mark paid refuses anything
/// else, so a payment can never invent a period.
bool isBillDueDate({
  required BillFrequency frequency,
  required String anchorDate,
  required String dueOn,
}) {
  if (!AppDates.isValidDbDate(dueOn)) return false;
  return billDueDatesBetween(
    frequency: frequency,
    anchorDate: anchorDate,
    start: dueOn,
    end: dueOn,
  ).isNotEmpty;
}

/// The occurrences to show for one calendar month, sorted by
/// due date then bill name.
///
/// An inactive bill's unpaid dues are hidden (deactivating stops
/// future dues), but a period it really paid still shows, so the
/// month's history stays complete.
List<BillOccurrence> billOccurrencesInMonth(
  BillOverview overview, {
  required int year,
  required int month,
}) {
  final start = _dbDate(year, month, 1);
  final end = _dbDate(year, month, _daysInMonth(year, month));
  final occurrences = <BillOccurrence>[];
  for (final bill in overview.bills) {
    final paid = overview.paymentsByPeriod(bill.id);
    for (final dueOn in billDueDatesBetween(
      frequency: bill.frequency,
      anchorDate: bill.anchorDate,
      start: start,
      end: end,
    )) {
      final periodKey = billPeriodKey(bill.frequency, dueOn);
      final payment = paid[periodKey];
      if (!bill.isActive && payment == null) continue;
      occurrences.add(
        BillOccurrence(
          bill: bill,
          dueOn: dueOn,
          periodKey: periodKey,
          payment: payment,
        ),
      );
    }
  }
  occurrences.sort((a, b) {
    final byDue = a.dueOn.compareTo(b.dueOn);
    if (byDue != 0) return byDue;
    final byName = a.bill.name.toLowerCase().compareTo(
      b.bill.name.toLowerCase(),
    );
    return byName != 0 ? byName : a.bill.id.compareTo(b.bill.id);
  });
  return occurrences;
}

/// The earliest unpaid due date of a bill (which may be overdue),
/// or null when the bill is inactive. This is the period Mark
/// paid offers first and the one the reminder watches: paying it
/// moves attention to the next period, so an overdue bill can
/// never be skipped over silently.
///
/// The search runs from the anchor to two years past [today], so
/// a bill paid far ahead still finds its next unpaid period.
BillOccurrence? earliestUnpaidOccurrence(
  Bill bill,
  List<BillPayment> payments,
  String today,
) {
  if (!bill.isActive) return null;
  final paidPeriods = {
    for (final payment in payments)
      if (payment.billId == bill.id) payment.periodKey,
  };
  final horizon = AppDates.addDays(today, 731);
  for (final dueOn in billDueDatesBetween(
    frequency: bill.frequency,
    anchorDate: bill.anchorDate,
    start: bill.anchorDate,
    end: horizon,
  )) {
    final periodKey = billPeriodKey(bill.frequency, dueOn);
    if (!paidPeriods.contains(periodKey)) {
      return BillOccurrence(bill: bill, dueOn: dueOn, periodKey: periodKey);
    }
  }
  return null;
}

/// True when this bill's period is already paid. The repository
/// re-checks this inside the writing transaction and the
/// database UNIQUE constraint is the final guard.
bool isBillPeriodPaid(
  List<BillPayment> payments, {
  required int billId,
  required String periodKey,
}) => payments.any(
  (payment) => payment.billId == billId && payment.periodKey == periodKey,
);

/// Money totals for one month's occurrences, PER CURRENCY:
/// QAR and BDT are never added together. A paid period counts
/// at its actual amount, an unpaid one at its fixed/estimate
/// amount; a variable bill with no estimate counts in
/// [unknownAmountCount] instead of being guessed as zero.
class BillMonthTotals {
  const BillMonthTotals({
    required this.expectedByCurrency,
    required this.paidByCurrency,
    required this.unknownAmountCount,
    required this.paidCount,
    required this.totalCount,
  });

  factory BillMonthTotals.from(List<BillOccurrence> occurrences) {
    final expected = <String, int>{};
    final paid = <String, int>{};
    var unknown = 0;
    var paidCount = 0;
    for (final occurrence in occurrences) {
      final currency = occurrence.bill.currencyCode;
      final total = occurrence.totalMinor;
      if (total == null) {
        unknown++;
      } else {
        expected[currency] = (expected[currency] ?? 0) + total;
      }
      final payment = occurrence.payment;
      if (payment != null) {
        paidCount++;
        paid[currency] = (paid[currency] ?? 0) + payment.amountMinor;
      }
    }
    return BillMonthTotals(
      expectedByCurrency: expected,
      paidByCurrency: paid,
      unknownAmountCount: unknown,
      paidCount: paidCount,
      totalCount: occurrences.length,
    );
  }

  /// Expected total per currency (paid periods at actual).
  final Map<String, int> expectedByCurrency;

  /// Already paid per currency.
  final Map<String, int> paidByCurrency;

  /// Occurrences with no known amount (variable, no estimate).
  final int unknownAmountCount;
  final int paidCount;
  final int totalCount;
}

/// What needs attention now: overdue bills and bills due in the
/// next 7 days (today included), amounts per currency.
class BillSummary {
  const BillSummary({
    required this.overdueCount,
    required this.overdueByCurrency,
    required this.overdueUnknownCount,
    required this.dueSoonCount,
    required this.dueSoonByCurrency,
    required this.dueSoonUnknownCount,
  });

  factory BillSummary.from(BillOverview overview, String today) {
    var overdueCount = 0;
    var overdueUnknown = 0;
    var dueSoonCount = 0;
    var dueSoonUnknown = 0;
    final overdueByCurrency = <String, int>{};
    final dueSoonByCurrency = <String, int>{};
    final soonEnd = AppDates.addDays(today, 7);
    for (final bill in overview.bills) {
      if (!bill.isActive) continue;
      final paidPeriods = {
        for (final payment in overview.payments)
          if (payment.billId == bill.id) payment.periodKey,
      };
      // Every unpaid due date up to a week from today: the ones
      // before today are overdue, the rest are due soon. A bill
      // behind by several periods counts each period, because
      // each one still has to be paid.
      for (final dueOn in billDueDatesBetween(
        frequency: bill.frequency,
        anchorDate: bill.anchorDate,
        start: bill.anchorDate,
        end: soonEnd,
      )) {
        final periodKey = billPeriodKey(bill.frequency, dueOn);
        if (paidPeriods.contains(periodKey)) continue;
        final isOverdue = dueOn.compareTo(today) < 0;
        final expected = bill.expectedMinor;
        if (isOverdue) {
          overdueCount++;
          if (expected == null) {
            overdueUnknown++;
          } else {
            overdueByCurrency[bill.currencyCode] =
                (overdueByCurrency[bill.currencyCode] ?? 0) + expected;
          }
        } else {
          dueSoonCount++;
          if (expected == null) {
            dueSoonUnknown++;
          } else {
            dueSoonByCurrency[bill.currencyCode] =
                (dueSoonByCurrency[bill.currencyCode] ?? 0) + expected;
          }
        }
      }
    }
    return BillSummary(
      overdueCount: overdueCount,
      overdueByCurrency: overdueByCurrency,
      overdueUnknownCount: overdueUnknown,
      dueSoonCount: dueSoonCount,
      dueSoonByCurrency: dueSoonByCurrency,
      dueSoonUnknownCount: dueSoonUnknown,
    );
  }

  final int overdueCount;
  final Map<String, int> overdueByCurrency;
  final int overdueUnknownCount;

  /// Unpaid, due today through 7 days from today.
  final int dueSoonCount;
  final Map<String, int> dueSoonByCurrency;
  final int dueSoonUnknownCount;

  int get attentionCount => overdueCount + dueSoonCount;
}

/// Cleaned, checked bill fields ready to write. Pure logic, so
/// validation is tested without a database; the repository turns
/// the [ArgumentError] into a showable message.
class BillInput {
  const BillInput._({
    required this.name,
    required this.amountMinor,
    required this.isVariable,
    required this.accountId,
    required this.categoryId,
    required this.frequency,
    required this.anchorDate,
    required this.remindDaysBefore,
    required this.isActive,
    required this.note,
  });

  final String name;

  /// Fixed amount, or estimate for a variable bill (may be null
  /// only when [isVariable]).
  final int? amountMinor;
  final bool isVariable;
  final int accountId;
  final int categoryId;
  final BillFrequency frequency;
  final String anchorDate;
  final int remindDaysBefore;
  final bool isActive;
  final String? note;

  static String? _clean(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static BillInput check({
    required String name,
    int? amountMinor,
    required bool isVariable,
    required int accountId,
    required int categoryId,
    required BillFrequency frequency,
    required String anchorDate,
    required int remindDaysBefore,
    required bool isActive,
    String? note,
  }) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      throw ArgumentError('Please enter a name for the bill.');
    }
    if (!isVariable && amountMinor == null) {
      throw ArgumentError(
        'Please enter the fixed amount, or turn on '
        '"amount varies" if it changes each time.',
      );
    }
    if (amountMinor != null && amountMinor <= 0) {
      throw ArgumentError('The amount must be greater than zero.');
    }
    if (accountId <= 0) {
      throw ArgumentError('Please choose the account this bill is paid from.');
    }
    if (categoryId <= 0) {
      throw ArgumentError('Please choose an expense category for this bill.');
    }
    if (!AppDates.isValidDbDate(anchorDate)) {
      throw ArgumentError('Please choose a valid first due date.');
    }
    if (remindDaysBefore < 0 || remindDaysBefore > 30) {
      throw ArgumentError('Remind days must be between 0 and 30.');
    }
    return BillInput._(
      name: cleanName,
      amountMinor: amountMinor,
      isVariable: isVariable,
      accountId: accountId,
      categoryId: categoryId,
      frequency: frequency,
      anchorDate: anchorDate,
      remindDaysBefore: remindDaysBefore,
      isActive: isActive,
      note: _clean(note),
    );
  }

  /// Checks a Mark paid entry. The due date itself is checked
  /// against the bill's rhythm by the repository, which has the
  /// bill; here the amount, account and paid date are checked.
  /// A future paid date is refused: the expense would not count
  /// in balances yet, so "paid" would be a lie until that day.
  static String? checkPayment({
    required int amountMinor,
    required int accountId,
    required String paidOn,
    required String today,
    String? note,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError('The paid amount must be greater than zero.');
    }
    if (accountId <= 0) {
      throw ArgumentError('Please choose the account the money went from.');
    }
    if (!AppDates.isValidDbDate(paidOn)) {
      throw ArgumentError('Please choose a valid payment date.');
    }
    if (paidOn.compareTo(today) > 0) {
      throw ArgumentError('The payment date cannot be in the future.');
    }
    return _clean(note);
  }
}
