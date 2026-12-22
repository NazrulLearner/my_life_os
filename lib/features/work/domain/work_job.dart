import '../../../core/utils/app_dates.dart';
import 'work_entry.dart';

/// How a job pays: per hour, per day, or a fixed monthly amount.
enum WorkPayType {
  hourly('hourly', 'Per hour'),
  daily('daily', 'Per day'),
  monthly('monthly', 'Monthly fixed');

  const WorkPayType(this.code, this.label);
  final String code;
  final String label;

  static WorkPayType fromCode(String code) =>
      values.firstWhere((t) => t.code == code, orElse: () => hourly);
}

/// When the money is paid.
enum WorkPaySchedule {
  daily('daily', 'Every day'),
  weekly('weekly', 'Weekly'),
  every15Days('every_15_days', 'Every 15 days'),
  monthlyDate('monthly_date', 'Monthly date');

  const WorkPaySchedule(this.code, this.label);
  final String code;
  final String label;

  static WorkPaySchedule fromCode(String code) =>
      values.firstWhere((s) => s.code == code, orElse: () => daily);
}

/// One job / company profile, entered ONCE when the work starts
/// (owner design 2026-12-22). Daily duty entries then only link to
/// it; the details are never re-typed. Only [company] is required —
/// everything else is optional and rates are never assumed.
class WorkJob {
  const WorkJob({
    required this.id,
    required this.company,
    this.site,
    this.contactName,
    this.contactPhone,
    this.payType = WorkPayType.hourly,
    this.rateMinor,
    this.overtimeRateMinor,
    this.paySchedule = WorkPaySchedule.daily,
    this.payDay,
    required this.startDate,
    this.endDate,
    this.isActive = true,
    this.note,
  });

  final int id;
  final String company;

  /// Workplace / site name.
  final String? site;

  /// Who the work came through, and their number (global format,
  /// e.g. +974 ... or +880 ...).
  final String? contactName;
  final String? contactPhone;

  final WorkPayType payType;

  /// Rate/amount in minor units, meaning depends on [payType]:
  /// per hour, per day, or the fixed monthly amount. Null = unknown.
  final int? rateMinor;

  /// Optional separate overtime rate per hour.
  final int? overtimeRateMinor;

  final WorkPaySchedule paySchedule;

  /// Weekly: weekday 1 (Mon) .. 7 (Sun). Monthly date: day 1..31.
  /// Null = use the start date's weekday / day. Unused otherwise.
  final int? payDay;

  /// 'YYYY-MM-DD'. Also the anchor for the every-15-days schedule.
  final String startDate;
  final String? endDate;

  /// False = archived (job finished). Archived jobs stay visible
  /// and can be unarchived; they are not offered for new duty.
  final bool isActive;
  final String? note;
}

/// Totals for the entries linked to one job.
class WorkJobSummary {
  const WorkJobSummary({
    required this.dutyDays,
    required this.basicMinutes,
    required this.overtimeMinutes,
    required this.extraJobs,
    required this.promisedMinor,
    required this.receivedMinor,
    required this.owedMinor,
  });

  final int dutyDays;
  final int basicMinutes;
  final int overtimeMinutes;
  final int extraJobs;
  final int promisedMinor;
  final int receivedMinor;
  final int owedMinor;

  static WorkJobSummary from(List<WorkEntry> entries, int jobId) {
    var dutyDays = 0, basic = 0, overtime = 0, extraJobs = 0;
    var promised = 0, received = 0, owed = 0;
    for (final e in entries) {
      if (e.jobId != jobId) continue;
      if (e.isDuty) {
        dutyDays++;
        basic += e.basicMinutes;
        overtime += e.overtimeMinutes;
      } else {
        extraJobs++;
      }
      if (e.promisedMinor != null) {
        promised += e.promisedMinor!;
        owed += e.owedMinor ?? 0;
      }
      received += e.receivedMinor;
    }
    return WorkJobSummary(
      dutyDays: dutyDays,
      basicMinutes: basic,
      overtimeMinutes: overtime,
      extraJobs: extraJobs,
      promisedMinor: promised,
      receivedMinor: received,
      owedMinor: owed,
    );
  }
}

/// Pure job maths: suggested promised amount and pay dates.
class WorkJobMath {
  WorkJobMath._();

  /// Suggested promised amount for one duty day under [job], or null
  /// when it cannot be worked out (no rate entered, or monthly pay —
  /// a monthly amount is never split into fake daily amounts).
  /// Hourly: basic hours x rate + overtime hours x overtime rate
  /// (the plain rate when no overtime rate is set).
  /// Daily: the daily rate + overtime hours x overtime rate (only
  /// when an overtime rate is set). Rounded to whole minor units.
  static int? suggestedPromisedMinor(
    WorkJob job, {
    required int basicMinutes,
    required int overtimeMinutes,
  }) {
    final rate = job.rateMinor;
    if (rate == null) return null;
    int forMinutes(int rateMinor, int minutes) =>
        (rateMinor * minutes + 30) ~/ 60; // round half up
    switch (job.payType) {
      case WorkPayType.hourly:
        return forMinutes(rate, basicMinutes) +
            forMinutes(job.overtimeRateMinor ?? rate, overtimeMinutes);
      case WorkPayType.daily:
        final ot = job.overtimeRateMinor;
        return rate + (ot == null ? 0 : forMinutes(ot, overtimeMinutes));
      case WorkPayType.monthly:
        return null;
    }
  }

  /// The next pay date on or after [todayDb] ('YYYY-MM-DD').
  ///
  /// - daily: today itself (paid the same day); before the job
  ///   starts, the start date.
  /// - weekly: the next chosen weekday (default: start weekday).
  /// - every 15 days: start date + 15, +30, ... (first pay is
  ///   15 days after starting).
  /// - monthly date: the chosen day of the month (default: start
  ///   day), clamped to the month's last day (31 -> 28/29 in Feb).
  static String nextPayDate(WorkJob job, String todayDb) {
    final start = AppDates.fromDb(job.startDate);
    final today = AppDates.fromDb(todayDb);
    final from = today.isBefore(start) ? start : today;
    switch (job.paySchedule) {
      case WorkPaySchedule.daily:
        return AppDates.toDb(from);
      case WorkPaySchedule.weekly:
        final weekday = job.payDay ?? start.weekday;
        final delta = (weekday - from.weekday) % 7;
        return AppDates.toDb(DateTime(from.year, from.month, from.day + delta));
      case WorkPaySchedule.every15Days:
        if (!today.isAfter(start)) {
          return AppDates.toDb(
            DateTime(start.year, start.month, start.day + 15),
          );
        }
        final elapsed = AppDates.daysBetween(job.startDate, todayDb);
        final periods = (elapsed + 14) ~/ 15; // ceil, at least 1 here
        return AppDates.toDb(
          DateTime(start.year, start.month, start.day + 15 * periods),
        );
      case WorkPaySchedule.monthlyDate:
        final day = job.payDay ?? start.day;
        DateTime inMonth(int year, int month) {
          final last = DateTime(year, month + 1, 0).day;
          return DateTime(year, month, day > last ? last : day);
        }

        var candidate = inMonth(from.year, from.month);
        if (candidate.isBefore(from)) {
          candidate = inMonth(from.year, from.month + 1);
        }
        return AppDates.toDb(candidate);
    }
  }

  /// True when a pay date has been reached (the most recent scheduled
  /// pay date is today or earlier, and the job has started) and money
  /// is still owed. Daily pay is due from the start date onwards.
  static bool isPayDue(WorkJob job, String todayDb, {required int owedMinor}) {
    if (owedMinor <= 0 || !job.isActive) return false;
    if (todayDb.compareTo(job.startDate) < 0) return false;
    // A pay date is reached exactly when the next one is not the
    // first future one of a fresh cycle: check the previous cycle.
    switch (job.paySchedule) {
      case WorkPaySchedule.daily:
        return true;
      case WorkPaySchedule.weekly:
        // Due once the first chosen weekday on/after start has passed.
        final first = nextPayDate(job, job.startDate);
        return todayDb.compareTo(first) >= 0;
      case WorkPaySchedule.every15Days:
        return AppDates.daysBetween(job.startDate, todayDb) >= 15;
      case WorkPaySchedule.monthlyDate:
        final first = nextPayDate(job, job.startDate);
        return todayDb.compareTo(first) >= 0;
    }
  }

  /// Global-format phone: optional +, digits with spaces/dashes/
  /// brackets, 6..20 characters. Empty is fine (field is optional).
  static bool isValidPhone(String text) {
    final clean = text.trim();
    if (clean.isEmpty) return true;
    return RegExp(r'^\+?[0-9][0-9 ()-]{4,18}[0-9]$').hasMatch(clean);
  }
}
