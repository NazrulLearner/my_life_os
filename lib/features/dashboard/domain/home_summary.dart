import '../../../core/utils/money.dart';
import '../../planner/domain/task.dart';
import '../../planner/domain/task_plan.dart';
import '../../recurring/domain/recurring.dart';
import '../../work/domain/work_entry.dart';
import 'dashboard_stats.dart';

/// Which screen a Today line opens.
enum TodayKind { task, recurring, duty }

/// One short line on the home "Today" card.
class TodayLine {
  const TodayLine(this.kind, this.text, {this.urgent = false});

  final TodayKind kind;
  final String text;

  /// Overdue things are shown in the error colour.
  final bool urgent;
}

/// Short, plain summaries for the calm home screen: the Today lines
/// and the one-line text under each "More" tile. Pure functions over
/// already-loaded data; every number is real, and an empty area gets
/// a plain descriptor instead of a fake zero.
class HomeSummary {
  HomeSummary._();

  /// Only what needs attention today, plus today's duty if recorded.
  /// Empty list = the card shows one calm "all clear" line.
  static List<TodayLine> todayLines({
    required List<PlannerTask> tasks,
    required RecurringOverview? recurring,
    required List<WorkEntry> workEntries,
    required String today,
    bool bangla = false,
  }) {
    final lines = <TodayLine>[];

    final attention = TaskPlan.attentionToday(tasks, today);
    if (attention.isNotEmpty) {
      final overdue = attention
          .where((t) => TaskPlan.groupOf(t, today) == TaskGroup.overdue)
          .length;
      final dueToday = attention.length - overdue;
      final parts = [
        if (dueToday > 0)
          bangla
              ? 'আজ $dueTodayটি কাজ'
              : '$dueToday ${dueToday == 1 ? 'task' : 'tasks'} today',
        if (overdue > 0) bangla ? '$overdueটি বাকি' : '$overdue overdue',
      ];
      lines.add(
        TodayLine(TodayKind.task, parts.join(' · '), urgent: overdue > 0),
      );
    }

    if (recurring != null) {
      for (final item in recurring.attention.take(2)) {
        lines.add(
          TodayLine(
            TodayKind.recurring,
            RecurringMath.pendingLabel(item, today, bangla: bangla),
            urgent: RecurringMath.isOverdue(item, today),
          ),
        );
      }
      if (recurring.attention.length > 2) {
        lines.add(
          TodayLine(
            TodayKind.recurring,
            bangla
                ? '+ আরও ${recurring.attention.length - 2}টি বাকি'
                : '+ ${recurring.attention.length - 2} more waiting',
          ),
        );
      }
    }

    final duty = WorkMath.dutyOn(workEntries, today);
    if (duty != null) {
      final overtime = duty.overtimeMinutes > 0
          ? ' + ${WorkMath.formatMinutes(duty.overtimeMinutes)} ${bangla ? 'ওভারটাইম' : 'overtime'}'
          : '';
      lines.add(
        TodayLine(
          TodayKind.duty,
          bangla
              ? 'ডিউটি শেষ · ${WorkMath.formatMinutes(duty.basicMinutes)}$overtime'
              : 'Duty done · ${WorkMath.formatMinutes(duty.basicMinutes)}$overtime',
        ),
      );
    }

    return lines;
  }

  static String workTileLine({
    required WorkMonthSummary month,
    required int totalOwedMinor,
    bool bangla = false,
  }) {
    if (totalOwedMinor > 0) {
      return bangla
          ? 'বাকি ${Money.format(totalOwedMinor)}'
          : 'Owed ${Money.format(totalOwedMinor)}';
    }
    if (month.dutyDays > 0) {
      return bangla
          ? 'এ মাসে ${month.dutyDays} দিন ডিউটি'
          : '${month.dutyDays} duty ${month.dutyDays == 1 ? 'day' : 'days'}'
                ' this month';
    }
    if (month.extraJobs > 0) {
      return bangla
          ? 'এ মাসে ${month.extraJobs}টি বাড়তি কাজ'
          : '${month.extraJobs} extra '
                '${month.extraJobs == 1 ? 'job' : 'jobs'} this month';
    }
    return bangla ? 'ডিউটি ও বাড়তি কাজ' : 'Duty & extra work';
  }

  static String remittanceTileLine({
    required RemittanceMonth month,
    bool bangla = false,
  }) {
    if (month.count == 0) {
      return bangla ? 'বাড়িতে টাকা পাঠান' : 'Send money home';
    }
    final pending = month.pendingCount > 0
        ? ' · ${month.pendingCount} ${bangla ? 'বাকি' : 'pending'}'
        : '';
    return bangla
        ? 'পাঠানো ${Money.format(month.sentMinor)}$pending'
        : 'Sent ${Money.format(month.sentMinor)}$pending';
  }

  static String recurringTileLine(
    RecurringOverview? overview, {
    bool bangla = false,
  }) {
    if (overview == null || overview.rules.isEmpty) {
      return bangla ? 'বেতন ও ভাড়া' : 'Salary & rent';
    }
    final attention = overview.attention;
    if (attention.length == 1) {
      return RecurringMath.pendingLabel(
        attention.first,
        overview.today,
        bangla: bangla,
      );
    }
    if (attention.length > 1) {
      return bangla
          ? '${attention.length}টি আপনার জন্য বাকি'
          : '${attention.length} waiting for you';
    }
    final next = overview.nextFixedDue;
    if (next != null) {
      return RecurringMath.pendingLabel(next, overview.today, bangla: bangla);
    }
    return bangla ? 'সব নিশ্চিত' : 'All confirmed';
  }

  static String plannerTileLine(
    List<PlannerTask> tasks,
    String today, {
    bool bangla = false,
  }) {
    final attention = TaskPlan.attentionToday(tasks, today);
    if (attention.isEmpty) return bangla ? 'আপনার কাজ' : 'Your tasks';
    final overdue = attention
        .where((t) => TaskPlan.groupOf(t, today) == TaskGroup.overdue)
        .length;
    if (overdue > 0) return bangla ? '$overdueটি বাকি' : '$overdue overdue';
    return bangla
        ? 'আজ ${attention.length}টি'
        : '${attention.length} due today';
  }

  static String monthlyTileLine(MonthTotals totals, {bool bangla = false}) {
    if (totals.isEmpty) return bangla ? 'মাসের রিপোর্ট' : 'Month report';
    final net = totals.netMinor;
    return bangla
        ? 'নিট ${net > 0 ? '+' : ''}${Money.format(net)}'
        : 'Net ${net > 0 ? '+' : ''}${Money.format(net)}';
  }
}
