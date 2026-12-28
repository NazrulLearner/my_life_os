import 'duty_slip.dart';
import 'work_entry.dart';
import 'work_job.dart';

/// Salary slip history: one slip per month per job — what was
/// expected, what was deducted, what actually arrived.
///
/// NO DOUBLE INCOME — the rule this whole module is built around.
/// The same salary can already be in the app three other ways:
///   1. Work receipts: paying a duty/extra entry posts an income
///      transaction (category "Work income") — see WorkRepository.
///   2. A recurring rule (the seeded flexible "Salary" rule):
///      confirming a month posts one income transaction.
///   3. A manual income entry (seeded category "Salary").
/// So a slip NEVER posts income by itself. Marking a slip received
/// makes the user choose, explicitly, one of three things:
///   - linkExisting: adopt an existing UNLINKED income transaction
///     (the picker only offers income that no receipt, recurring
///     month, loan, remittance, bill, reconciliation or other slip
///     owns, so one transaction can never serve two records);
///   - alreadyRecorded: the money is already counted elsewhere
///     (work receipts / recurring / cash) — the slip records the
///     amount and date, posts nothing, links nothing;
///   - createNew: "not recorded yet" — create exactly ONE income
///     transaction (category "Salary") in the chosen account.
/// The sheet pre-selects the safest choice (see
/// [SalaryLinkChoice.recommend]) and warns when work receipts or a
/// confirmed recurring month already record money for the period.
/// Invariant: one salary = at most one income transaction, and
/// salary_slips.transaction_id is UNIQUE.
///
/// Editing a received slip's amount/date/account updates its linked
/// transaction in the SAME database transaction, so slip, income
/// and balance can never disagree (the backup cross-check requires
/// amount/account/date to match exactly).
///
/// Deleting a slip, or undoing "received", NEVER deletes the linked
/// income transaction — it only unlinks it. The schema cannot tell
/// a slip-created income from an adopted manual one, and deleting
/// money the user recorded by hand would be the worst failure here.
/// The income stays as an ordinary Finance entry (now editable and
/// deletable there); the dialogs say so plainly. Deductions are
/// deleted with their slip in one transaction.
///
/// Amounts are QAR minor units, like all Work money. Expected is
/// the gross (before deductions); net expected = expected −
/// deductions; both differences are shown and labelled, never mixed.

enum SalarySlipStatus {
  expected('expected'),
  received('received');

  const SalarySlipStatus(this.code);
  final String code;

  static SalarySlipStatus fromCode(String code) =>
      code == 'received' ? received : expected;
}

/// Derived display state of a slip. Overdue = the period month is
/// fully over and the money is still not marked received.
enum SalarySlipState { received, waiting, overdue }

/// How marking received treats income. See the header: exactly one
/// of these, chosen by the user, never assumed silently.
enum SalaryIncomeChoice { linkExisting, alreadyRecorded, createNew }

/// One itemised deduction line on a slip (food, accommodation,
/// advance, ...). The total is always derived from the lines.
class SalaryDeduction {
  const SalaryDeduction({
    this.id,
    required this.name,
    required this.amountMinor,
    this.sortOrder = 0,
  });

  final int? id;
  final String name;
  final int amountMinor;
  final int sortOrder;
}

/// One saved salary slip with its deductions.
class SalarySlip {
  const SalarySlip({
    required this.id,
    required this.period,
    this.jobId,
    this.jobCompany,
    required this.employerName,
    required this.expectedMinor,
    this.actualReceivedMinor,
    this.receivedOn,
    this.accountId,
    this.accountName,
    this.transactionId,
    required this.status,
    this.note,
    this.deductions = const [],
  });

  final int id;

  /// 'YYYY-MM' — the month the salary is FOR, not when it arrived.
  final String period;
  final int? jobId;
  final String? jobCompany;
  final String employerName;

  /// Gross expected, before deductions. QAR minor units.
  final int expectedMinor;

  /// What really arrived. Null until received.
  final int? actualReceivedMinor;

  /// 'YYYY-MM-DD' the money arrived. Null until received.
  final String? receivedOn;

  /// Account the money went into (or is planned to). When
  /// [transactionId] is set this is that transaction's account;
  /// when the slip was marked "already recorded" it is only
  /// information — no balance is derived from it.
  final int? accountId;
  final String? accountName;

  /// The ONE income transaction for this salary, if the slip owns
  /// or adopted one. Null when already recorded elsewhere.
  final int? transactionId;
  final SalarySlipStatus status;
  final String? note;
  final List<SalaryDeduction> deductions;

  bool get isReceived => status == SalarySlipStatus.received;

  int get deductionsTotalMinor =>
      deductions.fold(0, (sum, d) => sum + d.amountMinor);

  /// Expected after deductions: what should actually arrive.
  int get netExpectedMinor => expectedMinor - deductionsTotalMinor;

  /// Actual − gross expected. Null until received.
  int? get differenceVsExpectedMinor =>
      actualReceivedMinor == null ? null : actualReceivedMinor! - expectedMinor;

  /// Actual − net expected (after deductions). Null until received.
  /// This is the "short / extra" number that matters day to day.
  int? get differenceVsNetMinor => actualReceivedMinor == null
      ? null
      : actualReceivedMinor! - netExpectedMinor;

  SalarySlipState stateOn(String todayDb) {
    if (isReceived) return SalarySlipState.received;
    final thisMonth = todayDb.substring(0, 7);
    return period.compareTo(thisMonth) < 0
        ? SalarySlipState.overdue
        : SalarySlipState.waiting;
  }

  int get year => int.parse(period.substring(0, 4));
  int get month => int.parse(period.substring(5, 7));
}

/// An existing income transaction the slip could adopt: unlinked,
/// QAR account, dated in the slip's period month or the month
/// after (salary for December often arrives in January).
class SalaryIncomeCandidate {
  const SalaryIncomeCandidate({
    required this.transactionId,
    required this.amountMinor,
    required this.occurredOn,
    required this.accountId,
    required this.accountName,
    this.categoryName,
    this.note,
  });

  final int transactionId;
  final int amountMinor;
  final String occurredOn;
  final int accountId;
  final String accountName;
  final String? categoryName;
  final String? note;

  bool get isSalaryCategory =>
      (categoryName ?? '').trim().toLowerCase() == 'salary';
  bool get isWorkIncomeCategory =>
      (categoryName ?? '').trim().toLowerCase() == 'work income';
}

/// Money for this job+period that is ALREADY recorded elsewhere:
/// work receipts (each with an account already posted income) and
/// confirmed recurring income months. Surfaced in the receive sheet
/// so the user is steered away from posting the salary twice.
class SalaryAlreadyRecorded {
  const SalaryAlreadyRecorded({
    this.workReceiptCount = 0,
    this.workReceiptTotalMinor = 0,
    this.workReceiptPostedMinor = 0,
    this.recurringCount = 0,
    this.recurringTotalMinor = 0,
    this.recurringTitles = const [],
  });

  final int workReceiptCount;

  /// Sum of those receipts, posted or not.
  final int workReceiptTotalMinor;

  /// Sum of the receipts that already posted an income transaction.
  final int workReceiptPostedMinor;
  final int recurringCount;
  final int recurringTotalMinor;
  final List<String> recurringTitles;

  bool get hasAny => workReceiptCount > 0 || recurringCount > 0;

  /// Income already in account balances for this salary.
  int get postedMinor => workReceiptPostedMinor + recurringTotalMinor;
}

/// Everything the Mark received sheet needs to make the safe
/// choice the easy choice.
class SalaryReceiveContext {
  const SalaryReceiveContext({
    required this.candidates,
    required this.alreadyRecorded,
  });

  final List<SalaryIncomeCandidate> candidates;
  final SalaryAlreadyRecorded alreadyRecorded;
}

/// Pure link-choice logic, kept here so it is testable without a
/// database.
class SalaryLinkChoice {
  SalaryLinkChoice._();

  /// Candidates in the order the picker shows them: exact amount
  /// first, then Salary / Work income category, then closest
  /// amount, then newest date.
  static List<SalaryIncomeCandidate> ranked(
    List<SalaryIncomeCandidate> candidates,
    int targetMinor,
  ) {
    final sorted = [...candidates];
    sorted.sort((a, b) {
      final aExact = a.amountMinor == targetMinor ? 0 : 1;
      final bExact = b.amountMinor == targetMinor ? 0 : 1;
      if (aExact != bExact) return aExact - bExact;
      int categoryRank(SalaryIncomeCandidate c) =>
          c.isSalaryCategory ? 0 : (c.isWorkIncomeCategory ? 1 : 2);
      final byCategory = categoryRank(a) - categoryRank(b);
      if (byCategory != 0) return byCategory;
      final byCloseness =
          (a.amountMinor - targetMinor).abs() -
          (b.amountMinor - targetMinor).abs();
      if (byCloseness != 0) return byCloseness;
      return b.occurredOn.compareTo(a.occurredOn);
    });
    return sorted;
  }

  /// The pre-selected choice in the receive sheet — always the
  /// one that cannot double-count:
  /// an exact-amount unlinked income exists → link it;
  /// else money is already recorded for the period → record
  /// nothing new; else the salary is not in the app yet → create.
  static SalaryIncomeChoice recommend({
    required List<SalaryIncomeCandidate> candidates,
    required int targetMinor,
    required SalaryAlreadyRecorded alreadyRecorded,
  }) {
    if (candidates.any((c) => c.amountMinor == targetMinor)) {
      return SalaryIncomeChoice.linkExisting;
    }
    if (alreadyRecorded.hasAny) return SalaryIncomeChoice.alreadyRecorded;
    return SalaryIncomeChoice.createNew;
  }
}

/// Where a suggested expected amount came from, so the form can
/// say so instead of presenting a mystery number.
enum SalaryExpectedSource { monthlyRate, workPromised, previousSlip }

class SalaryExpectedSuggestion {
  const SalaryExpectedSuggestion({
    required this.amountMinor,
    required this.source,
    this.dutyDays = 0,
    this.overtimeMinutes = 0,
  });

  final int amountMinor;
  final SalaryExpectedSource source;
  final int dutyDays;
  final int overtimeMinutes;
}

/// Suggested expected (gross) for [period]:
/// 1. a monthly-fixed job's rate, when set;
/// 2. else the promised total of the job's work entries that month
///    (the same duty-slip calculation: duty days at the job rate
///    plus extra entries) when it is above zero;
/// 3. else the previous slip's expected for the same job/employer.
/// Null when nothing is known — the amount is then typed by hand;
/// a rate is never invented.
SalaryExpectedSuggestion? suggestExpected({
  required WorkJob? job,
  required List<WorkEntry> entries,
  required String period,
  int? previousExpectedMinor,
}) {
  if (job != null &&
      job.payType == WorkPayType.monthly &&
      job.rateMinor != null &&
      job.rateMinor! > 0) {
    final duty = DutySlipData.build(
      entries: entries,
      job: job,
      noJobOnly: false,
      monthKey: period,
      employeeName: '',
    );
    return SalaryExpectedSuggestion(
      amountMinor: job.rateMinor!,
      source: SalaryExpectedSource.monthlyRate,
      dutyDays: duty.dutyDays,
      overtimeMinutes: duty.overtimeMinutes,
    );
  }
  if (job != null) {
    final duty = DutySlipData.build(
      entries: entries,
      job: job,
      noJobOnly: false,
      monthKey: period,
      employeeName: '',
    );
    if (duty.promisedMinor > 0) {
      return SalaryExpectedSuggestion(
        amountMinor: duty.promisedMinor,
        source: SalaryExpectedSource.workPromised,
        dutyDays: duty.dutyDays,
        overtimeMinutes: duty.overtimeMinutes,
      );
    }
  }
  if (previousExpectedMinor != null && previousExpectedMinor > 0) {
    return SalaryExpectedSuggestion(
      amountMinor: previousExpectedMinor,
      source: SalaryExpectedSource.previousSlip,
    );
  }
  return null;
}

/// One month of the yearly comparison (all slips of that month,
/// every job summed — they are all QAR salary).
class SalaryMonthTotals {
  const SalaryMonthTotals({
    required this.month,
    this.expectedMinor = 0,
    this.receivedMinor = 0,
    this.hasSlip = false,
  });

  final int month; // 1..12
  final int expectedMinor;
  final int receivedMinor;
  final bool hasSlip;
}

/// Yearly totals. Difference compares received against the NET
/// expected of the RECEIVED slips only — a slip still waiting must
/// not make the year look short. Deductions likewise count the
/// received slips (planned deductions on a waiting slip are not
/// money lost yet).
class SalaryYearTotals {
  const SalaryYearTotals({
    required this.year,
    required this.slipCount,
    required this.receivedCount,
    required this.expectedMinor,
    required this.receivedMinor,
    required this.deductionsMinor,
    required this.netExpectedOfReceivedMinor,
    required this.months,
  });

  final int year;
  final int slipCount;
  final int receivedCount;

  /// Gross expected of ALL slips in the year.
  final int expectedMinor;
  final int receivedMinor;

  /// Deductions on received slips.
  final int deductionsMinor;

  /// Net expected (gross − deductions) of received slips.
  final int netExpectedOfReceivedMinor;

  /// Received − net expected of received slips.
  int get differenceMinor => receivedMinor - netExpectedOfReceivedMinor;

  /// Always 12 entries, January first.
  final List<SalaryMonthTotals> months;

  static SalaryYearTotals from(List<SalarySlip> slips, int year) {
    final inYear = slips.where((s) => s.year == year).toList();
    var expected = 0, received = 0, deductions = 0, netReceived = 0;
    var receivedCount = 0;
    final monthExpected = List.filled(13, 0);
    final monthReceived = List.filled(13, 0);
    final monthHas = List.filled(13, false);
    for (final slip in inYear) {
      expected += slip.expectedMinor;
      monthExpected[slip.month] += slip.expectedMinor;
      monthHas[slip.month] = true;
      if (slip.isReceived) {
        receivedCount++;
        received += slip.actualReceivedMinor ?? 0;
        monthReceived[slip.month] += slip.actualReceivedMinor ?? 0;
        deductions += slip.deductionsTotalMinor;
        netReceived += slip.netExpectedMinor;
      }
    }
    return SalaryYearTotals(
      year: year,
      slipCount: inYear.length,
      receivedCount: receivedCount,
      expectedMinor: expected,
      receivedMinor: received,
      deductionsMinor: deductions,
      netExpectedOfReceivedMinor: netReceived,
      months: [
        for (var m = 1; m <= 12; m++)
          SalaryMonthTotals(
            month: m,
            expectedMinor: monthExpected[m],
            receivedMinor: monthReceived[m],
            hasSlip: monthHas[m],
          ),
      ],
    );
  }
}

/// 'YYYY-MM' helpers for slip periods.
class SalaryPeriod {
  SalaryPeriod._();

  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  static const _monthNamesBn = [
    'জানুয়ারি',
    'ফেব্রুয়ারি',
    'মার্চ',
    'এপ্রিল',
    'মে',
    'জুন',
    'জুলাই',
    'আগস্ট',
    'সেপ্টেম্বর',
    'অক্টোবর',
    'নভেম্বর',
    'ডিসেম্বর',
  ];

  static bool isValid(String period) =>
      RegExp(r'^\d{4}-(0[1-9]|1[0-2])$').hasMatch(period) &&
      int.parse(period.substring(0, 4)) >= 2000 &&
      int.parse(period.substring(0, 4)) <= 2100;

  static String of(int year, int month) =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';

  static String shift(String period, int months) {
    final year = int.parse(period.substring(0, 4));
    final month = int.parse(period.substring(5, 7));
    final moved = DateTime(year, month + months);
    return of(moved.year, moved.month);
  }

  static String label(String period, {bool bangla = false}) {
    final year = period.substring(0, 4);
    final month = int.parse(period.substring(5, 7));
    return '${(bangla ? _monthNamesBn : _monthNames)[month - 1]} $year';
  }

  static String monthName(int month, {bool bangla = false}) =>
      (bangla ? _monthNamesBn : _monthNames)[month - 1];

  /// First day of the period month, 'YYYY-MM-DD'.
  static String firstDay(String period) => '$period-01';

  /// Last day of the month AFTER the period: salary for a month
  /// often arrives early the next month, so candidate income and
  /// receipts are looked for up to here.
  static String windowEnd(String period) {
    final next = shift(period, 1);
    final year = int.parse(next.substring(0, 4));
    final month = int.parse(next.substring(5, 7));
    final last = DateTime(year, month + 1, 0).day;
    return '$next-${last.toString().padLeft(2, '0')}';
  }
}
