import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import '../../finance/domain/budget.dart';
import '../../finance/domain/transaction_type.dart';

/// A monthly income or expense the app ASKS about first (owner choice
/// 2026-12-21: ask first, he confirms, only then it posts — never
/// auto-posted, and no date or amount is ever assumed).
///
/// Two shapes, because his real life has both:
///  - flexible (salary): [amountMinor] null (the amount varies) and
///    [dayOfMonth] null (it may arrive on the 1st, the 10th or after
///    the 25th). The app asks "expected this month — received?" and he
///    enters the real amount and real date when the money arrives.
///  - fixed (room rent): amount known, [dayOfMonth] 10, remind a few
///    days before.
class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.kind,
    required this.title,
    this.amountMinor,
    required this.accountId,
    this.accountName,
    required this.categoryId,
    this.categoryName,
    this.dayOfMonth,
    this.remindDaysBefore = 3,
    this.isActive = true,
    this.note,
  });

  final int id;

  /// [TransactionType.income] or [TransactionType.expense].
  final TransactionType kind;
  final String title;

  /// Expected amount, or null = varies / not known (salary).
  final int? amountMinor;

  /// Default account offered when confirming (changeable then).
  final int accountId;
  final String? accountName;
  final int categoryId;
  final String? categoryName;

  /// Fixed day of the month (rent: 10), or null = any day this month.
  final int? dayOfMonth;
  final int remindDaysBefore;

  /// Paused rules ask nothing until resumed.
  final bool isActive;
  final String? note;

  bool get isFlexibleDay => dayOfMonth == null;
  bool get amountVaries => amountMinor == null;
}

enum OccurrenceStatus {
  pending('pending'),
  confirmed('confirmed'),
  skipped('skipped');

  const OccurrenceStatus(this.code);

  final String code;

  static OccurrenceStatus fromCode(String code) =>
      values.firstWhere((s) => s.code == code, orElse: () => pending);
}

/// One month of one rule. The confirmed amount and date live on the
/// linked transaction, never copied here, so they cannot disagree.
class RecurringOccurrence {
  const RecurringOccurrence({
    required this.id,
    required this.ruleId,
    required this.period,
    required this.status,
    this.transactionId,
    this.snoozedUntil,
    this.confirmedAmountMinor,
    this.confirmedOn,
    this.confirmedAccountName,
  });

  final int id;
  final int ruleId;

  /// 'YYYY-MM'.
  final String period;
  final OccurrenceStatus status;
  final int? transactionId;

  /// 'YYYY-MM-DD' the "remind me later" snooze ends, pending only.
  final String? snoozedUntil;

  /// From the linked transaction, when confirmed.
  final int? confirmedAmountMinor;
  final String? confirmedOn;
  final String? confirmedAccountName;

  bool get isPending => status == OccurrenceStatus.pending;

  /// Pending and not snoozed into the future: it wants attention now.
  bool needsAttention(String today) =>
      isPending &&
      (snoozedUntil == null || snoozedUntil!.compareTo(today) <= 0);
}

/// A rule together with its occurrence for one period (usually the
/// current month, or a still-pending past month).
class RecurringItem {
  const RecurringItem({required this.rule, required this.occurrence});

  final RecurringRule rule;
  final RecurringOccurrence occurrence;
}

/// Everything the Recurring screen and the home card need, in one read.
class RecurringOverview {
  const RecurringOverview({
    required this.rules,
    required this.pending,
    required this.currentByRuleId,
    required this.today,
  });

  final List<RecurringRule> rules;

  /// Still-pending months of ACTIVE rules, oldest period first. A past
  /// month stays here (overdue) until confirmed or skipped; missed
  /// months are never back-filled, only the current month is created.
  final List<RecurringItem> pending;

  /// This month's occurrence per rule id, whatever its status.
  final Map<int, RecurringOccurrence> currentByRuleId;

  /// 'YYYY-MM-DD' the overview was built for.
  final String today;

  String get currentPeriod => today.substring(0, 7);

  /// Pending months that want attention now (not snoozed).
  List<RecurringItem> get attention => [
    for (final item in pending)
      if (item.occurrence.needsAttention(today)) item,
  ];

  List<RecurringItem> get snoozed => [
    for (final item in pending)
      if (!item.occurrence.needsAttention(today)) item,
  ];

  /// The nearest fixed-day pending item (rent), overdue first, then
  /// soonest due. Null when no fixed-day month is waiting.
  RecurringItem? get nextFixedDue {
    RecurringItem? best;
    String? bestDue;
    for (final item in pending) {
      final due = RecurringMath.dueDate(item.rule, item.occurrence.period);
      if (due == null) continue;
      if (bestDue == null || due.compareTo(bestDue) < 0) {
        best = item;
        bestDue = due;
      }
    }
    return best;
  }
}

/// Pure recurring maths: periods, due dates, labels and the guards.
/// No database or Flutter code, so it is unit-tested directly.
class RecurringMath {
  RecurringMath._();

  /// '2026-12-21' -> '2026-12'.
  static String periodOf(String dbDate) => dbDate.substring(0, 7);

  static String nextPeriod(String period) {
    final year = int.parse(period.substring(0, 4));
    final month = int.parse(period.substring(5, 7));
    final next = DateTime(year, month + 1, 1);
    return '${next.year.toString().padLeft(4, '0')}-'
        '${next.month.toString().padLeft(2, '0')}';
  }

  /// The due date 'YYYY-MM-DD' of [rule] in [period], or null for a
  /// flexible rule (any day this month). A day past the end of a short
  /// month clamps to its last day (day 31 in February -> 28th/29th).
  static String? dueDate(RecurringRule rule, String period) {
    final day = rule.dayOfMonth;
    if (day == null) return null;
    final year = int.parse(period.substring(0, 4));
    final month = int.parse(period.substring(5, 7));
    final lastDay = DateTime(year, month + 1, 0).day;
    final clamped = day > lastDay ? lastDay : day;
    return '$period-${clamped.toString().padLeft(2, '0')}';
  }

  /// Whole days from [today] until the due date. Negative = overdue.
  /// Null for a flexible rule.
  static int? daysUntilDue(RecurringRule rule, String period, String today) {
    final due = dueDate(rule, period);
    if (due == null) return null;
    return AppDates.daysBetween(today, due);
  }

  static bool isOverdue(RecurringItem item, String today) {
    if (!item.occurrence.isPending) return false;
    final days = daysUntilDue(item.rule, item.occurrence.period, today);
    if (days != null) return days < 0;
    // Flexible: a past month still unconfirmed is overdue; the
    // current month is simply "expected sometime this month".
    return item.occurrence.period.compareTo(periodOf(today)) < 0;
  }

  /// Short status for a pending item, e.g. "Rent due in 3 days",
  /// "Rent overdue by 2 days", "Salary expected this month".
  static String pendingLabel(
    RecurringItem item,
    String today, {
    bool bangla = false,
  }) {
    final title = item.rule.title;
    final days = daysUntilDue(item.rule, item.occurrence.period, today);
    if (days == null) {
      if (bangla) {
        return isOverdue(item, today)
            ? '$title ${monthLabel(item.occurrence.period, bangla: true)}-এর জন্য এখনো নিশ্চিত হয়নি'
            : '$title এ মাসে আসার কথা';
      }
      return isOverdue(item, today)
          ? '$title still not confirmed for ${monthLabel(item.occurrence.period)}'
          : '$title expected this month';
    }
    if (bangla) {
      if (days == 0) return '$title আজ বাকি';
      if (days == 1) return '$title আগামীকাল বাকি';
      if (days > 1) return '$title $days দিনে বাকি';
      if (days == -1) return '$title 1 দিন দেরি';
      return '$title ${-days} দিন দেরি';
    }
    if (days == 0) return '$title due today';
    if (days == 1) return '$title due tomorrow';
    if (days > 1) return '$title due in $days days';
    if (days == -1) return '$title overdue by 1 day';
    return '$title overdue by ${-days} days';
  }

  /// The confirm question, e.g. "Salary expected this month — received?"
  /// or "Room rent due 10 Dec — paid?".
  static String confirmQuestion(
    RecurringItem item,
    String today, {
    bool bangla = false,
  }) {
    final verb = item.rule.kind == TransactionType.income
        ? (bangla ? 'পেয়েছেন' : 'received')
        : (bangla ? 'দিয়েছেন' : 'paid');
    final due = dueDate(item.rule, item.occurrence.period);
    if (due == null) {
      if (bangla) {
        final when = item.occurrence.period == periodOf(today)
            ? 'এ মাসে'
            : '${monthLabel(item.occurrence.period, bangla: true)}-এ';
        return '${item.rule.title} $when আসার কথা — $verb?';
      }
      final when = item.occurrence.period == periodOf(today)
          ? 'this month'
          : 'in ${monthLabel(item.occurrence.period)}';
      return '${item.rule.title} expected $when — $verb?';
    }
    return bangla
        ? '${item.rule.title} ${AppDates.display(AppDates.fromDb(due))} বাকি — $verb?'
        : '${item.rule.title} due ${AppDates.display(AppDates.fromDb(due))}'
              ' — $verb?';
  }

  /// '2026-12' -> 'December 2026'.
  static String monthLabel(String period, {bool bangla = false}) {
    const names = [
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
    const banglaNames = [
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
    final month = int.parse(period.substring(5, 7));
    return '${bangla ? banglaNames[month - 1] : names[month - 1]} '
        '${period.substring(0, 4)}';
  }

  /// What the rule list shows as "next expected", given this month's
  /// occurrence (null when none exists yet, e.g. a paused rule).
  static String nextExpectedLabel(
    RecurringRule rule,
    RecurringOccurrence? current,
    String today, {
    bool bangla = false,
  }) {
    if (!rule.isActive) return bangla ? 'বন্ধ আছে' : 'Paused';
    final period = periodOf(today);
    final doneThisMonth =
        current != null && current.status != OccurrenceStatus.pending;
    final targetPeriod = doneThisMonth ? nextPeriod(period) : period;
    final due = dueDate(rule, targetPeriod);
    if (due == null) {
      if (bangla) {
        return doneThisMonth
            ? 'পরেরটা ${monthLabel(targetPeriod, bangla: true)}-এ'
            : 'এ মাসের কোনো এক সময়';
      }
      return doneThisMonth
          ? 'Next expected in ${monthLabel(targetPeriod)}'
          : 'Expected sometime this month';
    }
    return bangla
        ? 'বাকি ${AppDates.display(AppDates.fromDb(due))}'
        : 'Due ${AppDates.display(AppDates.fromDb(due))}';
  }

  /// Which (rule, current period) occurrences still have to be
  /// created. Only the CURRENT month is ever created — missed months
  /// are not back-filled — and a month that already exists (pending,
  /// confirmed or skipped) is never created again, so running this on
  /// every app open is idempotent.
  static List<int> ruleIdsNeedingCurrentOccurrence({
    required List<RecurringRule> rules,
    required Set<int> ruleIdsWithCurrentOccurrence,
  }) {
    return [
      for (final rule in rules)
        if (rule.isActive && !ruleIdsWithCurrentOccurrence.contains(rule.id))
          rule.id,
    ];
  }

  // Guards: only a pending month can be confirmed, skipped or snoozed;
  // only a skipped month can be un-skipped; only a confirmed month can
  // have its confirmation undone. Anything else would post twice or
  // lose the link between the month and its transaction.
  static bool canConfirm(OccurrenceStatus status) =>
      status == OccurrenceStatus.pending;
  static bool canSkip(OccurrenceStatus status) =>
      status == OccurrenceStatus.pending;
  static bool canUnskip(OccurrenceStatus status) =>
      status == OccurrenceStatus.skipped;
  static bool canUndoConfirmation(OccurrenceStatus status) =>
      status == OccurrenceStatus.confirmed;

  /// The transaction a confirmation will post. The amount and date are
  /// the REAL ones he entered (salary varies; rent is prefilled but
  /// editable) — the rule's expected amount is never posted blindly.
  /// Throws [ArgumentError] with a plain-words message when invalid.
  static ({
    TransactionType type,
    int amountMinor,
    String occurredOn,
    String note,
  })
  confirmDraft({
    required RecurringRule rule,
    required int amountMinor,
    required String occurredOn,
  }) {
    if (amountMinor <= 0) {
      throw ArgumentError('Enter the real amount, greater than zero.');
    }
    if (!AppDates.isValidDbDate(occurredOn)) {
      throw ArgumentError('The date is not a real date.');
    }
    final note = (rule.note ?? '').trim();
    return (
      type: rule.kind,
      amountMinor: amountMinor,
      occurredOn: occurredOn,
      note: note.isEmpty ? rule.title : '${rule.title} · $note',
    );
  }

  /// The Food budget of a month, if one was set. Food is daily market
  /// shopping, so its month total is the sum of those small expenses
  /// (already calculated as [Budget.spentMinor] from transactions).
  static Budget? foodBudget(List<Budget> budgets) {
    for (final budget in budgets) {
      if (budget.categoryName.trim().toLowerCase() == 'food') return budget;
    }
    return null;
  }

  /// "Food: QAR 820.00 of QAR 1,000.00 · QAR 180.00 left" (or over).
  static String foodBudgetLabel(Budget budget, {bool bangla = false}) {
    if (bangla) {
      final base =
          'খাবার: ${Money.format(budget.spentMinor)} / '
          '${Money.format(budget.amountMinor)}';
      return budget.isOver
          ? '$base · ${Money.format(budget.overMinor)} বেশি'
          : '$base · ${Money.format(budget.remainingMinor)} বাকি';
    }
    final base =
        'Food: ${Money.format(budget.spentMinor)} of '
        '${Money.format(budget.amountMinor)}';
    return budget.isOver
        ? '$base · over by ${Money.format(budget.overMinor)}'
        : '$base · ${Money.format(budget.remainingMinor)} left';
  }
}
