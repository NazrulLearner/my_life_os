import '../../../core/utils/app_dates.dart';

/// Duty day or extra job (plumbing, sewing, ... for someone else).
enum WorkKind {
  duty('duty', 'Duty'),
  extra('extra', 'Extra work');

  const WorkKind(this.code, this.label);

  final String code;
  final String label;

  static WorkKind fromCode(String code) =>
      values.firstWhere((kind) => kind.code == code, orElse: () => duty);
}

/// One duty day or one extra job.
///
/// Hours are whole minutes (600 = 10 hours) so half hours are exact.
/// [promisedMinor] is what was agreed, or null when it is not known —
/// rates are never assumed, so money totals only ever come from
/// amounts that were actually entered. [receivedMinor] is the total
/// received so far and always equals the sum of the entry's receipts.
class WorkEntry {
  const WorkEntry({
    required this.id,
    required this.kind,
    required this.workDate,
    required this.basicMinutes,
    required this.overtimeMinutes,
    this.title,
    this.personName,
    this.promisedMinor,
    required this.receivedMinor,
    this.note,
    this.receiptCount = 0,
    this.jobId,
  });

  final int id;
  final WorkKind kind;

  /// 'YYYY-MM-DD'.
  final String workDate;
  final int basicMinutes;
  final int overtimeMinutes;

  /// Extra work only: what the work was, and who it was for.
  final String? title;
  final String? personName;

  /// Agreed amount in minor units, or null = not known.
  final int? promisedMinor;
  final int receivedMinor;
  final String? note;
  final int receiptCount;

  /// Linked job/company profile (schema v9), or null for entries
  /// recorded without one. Old entries keep working with null.
  final int? jobId;

  bool get isDuty => kind == WorkKind.duty;
  bool get isFriday => WorkMath.isFriday(workDate);

  /// Still owed, or null when the promised amount is not known.
  int? get owedMinor {
    final promised = promisedMinor;
    if (promised == null) return null;
    final owed = promised - receivedMinor;
    return owed > 0 ? owed : 0;
  }

  bool get isFullyPaid => promisedMinor != null && owedMinor == 0;

  String get displayTitle {
    if (isDuty) return 'Duty';
    final cleanTitle = title?.trim() ?? '';
    return cleanTitle.isEmpty ? 'Extra work' : cleanTitle;
  }

  /// Who owes the money, for the owed-by-person list.
  String get owedLabel {
    final person = personName?.trim() ?? '';
    if (person.isNotEmpty) return person;
    return isDuty ? 'Duty / salary' : displayTitle;
  }
}

/// One payment received for a work entry. A job can be paid in parts,
/// so an entry can have several receipts. When [accountId] is set the
/// receipt also posted one income transaction ([transactionId]) into
/// that account, and the two are always changed together.
class WorkReceipt {
  const WorkReceipt({
    required this.id,
    required this.workEntryId,
    required this.amountMinor,
    required this.receivedOn,
    this.accountId,
    this.accountName,
    this.transactionId,
    this.note,
  });

  final int id;
  final int workEntryId;
  final int amountMinor;

  /// 'YYYY-MM-DD'.
  final String receivedOn;
  final int? accountId;
  final String? accountName;
  final int? transactionId;
  final String? note;
}

/// Pure work maths: hours, owed amounts and month summaries.
/// No database or Flutter code, so it is unit-tested directly.
class WorkMath {
  WorkMath._();

  /// A basic duty day: 10 hours.
  static const int basicDutyMinutes = 600;

  static bool isFriday(String dbDate) =>
      AppDates.fromDb(dbDate).weekday == DateTime.friday;

  /// 600 -> '10 h', 90 -> '1.5 h', 45 -> '45 min', 0 -> '0 h'.
  static String formatMinutes(int minutes) {
    if (minutes == 0) return '0 h';
    if (minutes % 60 == 0) return '${minutes ~/ 60} h';
    if (minutes % 30 == 0) {
      final hours = minutes / 60;
      return '${hours.toStringAsFixed(1)} h';
    }
    if (minutes < 60) return '$minutes min';
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  /// Can [amountMinor] still be received on an entry?
  /// A known promised amount caps the total received; an unknown
  /// promised amount (null) accepts any positive payment.
  static bool canReceive({
    required int? promisedMinor,
    required int alreadyReceivedMinor,
    required int amountMinor,
  }) {
    if (amountMinor <= 0) return false;
    if (promisedMinor == null) return true;
    return alreadyReceivedMinor + amountMinor <= promisedMinor;
  }

  /// The entry for [dbDate]'s duty, if one was recorded.
  static WorkEntry? dutyOn(List<WorkEntry> entries, String dbDate) {
    for (final entry in entries) {
      if (entry.isDuty && entry.workDate == dbDate) return entry;
    }
    return null;
  }
}

/// Totals for one month ('YYYY-MM'), from the entries whose work date
/// falls in that month. Money totals only include amounts that were
/// entered: entries with an unknown promised amount add nothing to
/// [promisedMinor] or [owedMinor].
class WorkMonthSummary {
  const WorkMonthSummary({
    required this.monthKey,
    required this.dutyDays,
    required this.basicMinutes,
    required this.overtimeMinutes,
    required this.extraJobs,
    required this.promisedMinor,
    required this.receivedMinor,
    required this.owedMinor,
    required this.owedByPerson,
  });

  final String monthKey;
  final int dutyDays;
  final int basicMinutes;
  final int overtimeMinutes;
  final int extraJobs;
  final int promisedMinor;
  final int receivedMinor;
  final int owedMinor;

  /// Person -> still owed, biggest first. Only known promised amounts.
  final List<({String person, int owedMinor})> owedByPerson;

  int get totalDutyMinutes => basicMinutes + overtimeMinutes;

  static WorkMonthSummary from(List<WorkEntry> entries, String monthKey) {
    var dutyDays = 0;
    var basic = 0;
    var overtime = 0;
    var extraJobs = 0;
    var promised = 0;
    var received = 0;
    var owed = 0;
    final byPerson = <String, int>{};
    for (final entry in entries) {
      if (!entry.workDate.startsWith(monthKey)) continue;
      if (entry.isDuty) {
        dutyDays++;
        basic += entry.basicMinutes;
        overtime += entry.overtimeMinutes;
      } else {
        extraJobs++;
      }
      if (entry.promisedMinor != null) {
        promised += entry.promisedMinor!;
        owed += entry.owedMinor ?? 0;
        final entryOwed = entry.owedMinor ?? 0;
        if (entryOwed > 0) {
          byPerson.update(
            entry.owedLabel,
            (value) => value + entryOwed,
            ifAbsent: () => entryOwed,
          );
        }
      }
      received += entry.receivedMinor;
    }
    final owedList =
        byPerson.entries
            .map((e) => (person: e.key, owedMinor: e.value))
            .toList()
          ..sort((a, b) {
            final byAmount = b.owedMinor.compareTo(a.owedMinor);
            return byAmount != 0
                ? byAmount
                : a.person.toLowerCase().compareTo(b.person.toLowerCase());
          });
    return WorkMonthSummary(
      monthKey: monthKey,
      dutyDays: dutyDays,
      basicMinutes: basic,
      overtimeMinutes: overtime,
      extraJobs: extraJobs,
      promisedMinor: promised,
      receivedMinor: received,
      owedMinor: owed,
      owedByPerson: owedList,
    );
  }

  /// Still owed across ALL entries (every month), known amounts only.
  static int totalOwed(List<WorkEntry> entries) =>
      entries.fold(0, (sum, entry) => sum + (entry.owedMinor ?? 0));
}
