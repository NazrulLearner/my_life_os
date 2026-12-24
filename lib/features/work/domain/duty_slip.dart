import 'dart:convert';

import '../../../core/utils/money.dart';
import 'work_entry.dart';
import 'work_job.dart';

/// One day cell on a duty slip. Status is derived, never invented:
/// a recorded duty entry is Present, a Friday with no entry is
/// Holiday (weekly holiday), any other day with no entry is '—'.
enum SlipDayStatus { present, holiday, none }

class SlipDay {
  const SlipDay({
    required this.day,
    required this.status,
    required this.overtimeMinutes,
    this.amountMinor,
  });
  final int day;
  final SlipDayStatus status;
  final int overtimeMinutes;

  /// Promised amount for the day, or null when unknown (shown '—').
  final int? amountMinor;

  String get statusLabel => switch (status) {
    SlipDayStatus.present => 'Present',
    SlipDayStatus.holiday => 'Holiday',
    SlipDayStatus.none => '—',
  };
}

/// Everything one exported slip shows, built from real entries for
/// one job (or all work / no-job entries) in one month.
class DutySlipData {
  const DutySlipData({
    required this.employeeName,
    required this.monthKey,
    required this.monthLabel,
    required this.daysInMonth,
    required this.days,
    required this.job,
    required this.extraEntries,
    required this.dutyDays,
    required this.basicMinutes,
    required this.overtimeMinutes,
    required this.promisedMinor,
    required this.receivedMinor,
    required this.owedMinor,
    required this.hasReceipts,
  });

  final String employeeName;

  /// 'YYYY-MM'
  final String monthKey;
  final String monthLabel;
  final int daysInMonth;
  final List<SlipDay> days;
  final WorkJob? job;
  final List<WorkEntry> extraEntries;
  final int dutyDays;
  final int basicMinutes;
  final int overtimeMinutes;
  final int promisedMinor;
  final int receivedMinor;
  final int owedMinor;
  final bool hasReceipts;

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

  /// Owner split rule (2026-12-24): two side-by-side columns.
  /// 31 days -> left 16, right 15. 30 -> 15+15, 29 -> 15+14,
  /// 28 -> 15+13.
  static ({int left, int right}) columnSplit(int daysInMonth) {
    final left = daysInMonth >= 31 ? 16 : 15;
    final cappedLeft = left > daysInMonth ? daysInMonth : left;
    return (left: cappedLeft, right: daysInMonth - cappedLeft);
  }

  List<SlipDay> get leftDays => days.sublist(0, columnSplit(daysInMonth).left);
  List<SlipDay> get rightDays => days.sublist(columnSplit(daysInMonth).left);

  String get rateLabel {
    final job = this.job;
    if (job == null || job.rateMinor == null) return '—';
    final amount = Money.format(job.rateMinor!);
    return switch (job.payType) {
      WorkPayType.hourly => '$amount / hour',
      WorkPayType.daily => '$amount / day',
      WorkPayType.monthly => '$amount / month',
    };
  }

  String get payScheduleLabel => job?.paySchedule.label ?? '—';

  static DutySlipData build({
    required List<WorkEntry> entries,
    required WorkJob? job,

    /// When [job] is null: true = only entries with no job,
    /// false = all work in the month.
    required bool noJobOnly,
    required String monthKey,
    required String employeeName,
  }) {
    final year = int.parse(monthKey.substring(0, 4));
    final month = int.parse(monthKey.substring(5, 7));
    final daysInMonth = DateTime(year, month + 1, 0).day;

    bool included(WorkEntry e) {
      if (!e.workDate.startsWith(monthKey)) return false;
      if (job != null) return e.jobId == job.id;
      return noJobOnly ? e.jobId == null : true;
    }

    final monthEntries = entries.where(included).toList();
    final dutyByDay = <int, WorkEntry>{};
    final extras = <WorkEntry>[];
    for (final e in monthEntries) {
      if (e.isDuty) {
        dutyByDay[int.parse(e.workDate.substring(8, 10))] = e;
      } else {
        extras.add(e);
      }
    }
    extras.sort((a, b) => a.workDate.compareTo(b.workDate));

    int? amountFor(WorkEntry e) {
      if (e.promisedMinor != null) return e.promisedMinor;
      if (job != null && e.isDuty) {
        return WorkJobMath.suggestedPromisedMinor(
          job,
          basicMinutes: e.basicMinutes,
          overtimeMinutes: e.overtimeMinutes,
        );
      }
      return null;
    }

    final days = <SlipDay>[];
    for (var d = 1; d <= daysInMonth; d++) {
      final entry = dutyByDay[d];
      if (entry != null) {
        days.add(
          SlipDay(
            day: d,
            status: SlipDayStatus.present,
            overtimeMinutes: entry.overtimeMinutes,
            amountMinor: amountFor(entry),
          ),
        );
      } else {
        final isFriday = DateTime(year, month, d).weekday == DateTime.friday;
        days.add(
          SlipDay(
            day: d,
            status: isFriday ? SlipDayStatus.holiday : SlipDayStatus.none,
            overtimeMinutes: 0,
            amountMinor: isFriday ? 0 : null,
          ),
        );
      }
    }

    var promised = 0, received = 0, owed = 0;
    var basic = 0, overtime = 0;
    var hasReceipts = false;
    for (final e in monthEntries) {
      if (e.isDuty) {
        basic += e.basicMinutes;
        overtime += e.overtimeMinutes;
      }
      final amount = amountFor(e);
      if (amount != null) {
        promised += amount;
        final due = amount - e.receivedMinor;
        owed += due > 0 ? due : 0;
      }
      received += e.receivedMinor;
      if (e.receiptCount > 0 || e.receivedMinor > 0) hasReceipts = true;
    }

    return DutySlipData(
      employeeName: employeeName.trim().isEmpty
          ? 'Nazrul'
          : employeeName.trim(),
      monthKey: monthKey,
      monthLabel: '${_monthNames[month - 1]} $year',
      daysInMonth: daysInMonth,
      days: days,
      job: job,
      extraEntries: extras,
      dutyDays: dutyByDay.length,
      basicMinutes: basic,
      overtimeMinutes: overtime,
      promisedMinor: promised,
      receivedMinor: received,
      owedMinor: owed,
      hasReceipts: hasReceipts,
    );
  }
}

/// CSV (Excel) bytes for a slip: UTF-8 BOM + CRLF + quoting, same
/// convention as the monthly report export, so Bangla opens in Excel.
List<int> dutySlipCsv(DutySlipData data, String formatName) {
  String field(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n') ||
        value.contains('\r')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  String amount(int? minor) => minor == null ? '' : Money.toPlainText(minor);
  final job = data.job;
  final lines = <String>[
    'Duty Slip,${field(formatName)}',
    'Name,${field(data.employeeName)}',
    'Month,${field(data.monthLabel)}',
    'Company,${field(job?.company ?? '')}',
    'Site,${field(job?.site ?? '')}',
    'Through,${field(job?.contactName ?? '')}',
    'Rate,${field(data.rateLabel)}',
    'Pay schedule,${field(data.payScheduleLabel)}',
    '',
    'date,status,overtime_hours,amount_qr',
    for (final d in data.days)
      [
        '${data.monthKey}-${d.day.toString().padLeft(2, '0')}',
        d.statusLabel,
        d.overtimeMinutes == 0
            ? ''
            : (d.overtimeMinutes / 60).toStringAsFixed(2),
        amount(d.amountMinor),
      ].join(','),
    '',
    'Duty days,${data.dutyDays}',
    'Overtime hours,${(data.overtimeMinutes / 60).toStringAsFixed(2)}',
    'Total payable QR,${amount(data.promisedMinor)}',
    'Paid QR,${amount(data.receivedMinor)}',
    'Balance due QR,${amount(data.owedMinor)}',
    if (data.extraEntries.isNotEmpty) ...[
      '',
      'extra_work_date,title,person,promised_qr,received_qr',
      for (final e in data.extraEntries)
        [
          e.workDate,
          field(e.displayTitle),
          field(e.personName ?? ''),
          amount(e.promisedMinor),
          amount(e.receivedMinor),
        ].join(','),
    ],
  ];
  return [0xEF, 0xBB, 0xBF, ...utf8.encode('${lines.join('\r\n')}\r\n')];
}

String dutySlipFileName(String monthKey, int formatNumber, String ext) =>
    'duty-slip_${monthKey}_format$formatNumber.$ext';
