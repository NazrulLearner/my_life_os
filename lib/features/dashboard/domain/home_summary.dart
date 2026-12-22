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
  }) {
    final lines = <TodayLine>[];

    final attention = TaskPlan.attentionToday(tasks, today);
    if (attention.isNotEmpty) {
      final overdue = attention
          .where((t) => TaskPlan.groupOf(t, today) == TaskGroup.overdue)
          .length;
      final dueToday = attention.length - overdue;
      final parts = [
        if (dueToday > 0) '$dueToday ${dueToday == 1 ? 'task' : 'tasks'} today',
        if (overdue > 0) '$overdue overdue',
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
            RecurringMath.pendingLabel(item, today),
            urgent: RecurringMath.isOverdue(item, today),
          ),
        );
      }
      if (recurring.attention.length > 2) {
        lines.add(
          TodayLine(
            TodayKind.recurring,
            '+ ${recurring.attention.length - 2} more waiting',
          ),
        );
      }
    }

    final duty = WorkMath.dutyOn(workEntries, today);
    if (duty != null) {
      final overtime = duty.overtimeMinutes > 0
          ? ' + ${WorkMath.formatMinutes(duty.overtimeMinutes)} overtime'
          : '';
      lines.add(
        TodayLine(
          TodayKind.duty,
          'Duty done · ${WorkMath.formatMinutes(duty.basicMinutes)}$overtime',
        ),
      );
    }

    return lines;
  }

  static String workTileLine({
    required WorkMonthSummary month,
    required int totalOwedMinor,
  }) {
    if (totalOwedMinor > 0) return 'Owed ${Money.format(totalOwedMinor)}';
    if (month.dutyDays > 0) {
      return '${month.dutyDays} duty ${month.dutyDays == 1 ? 'day' : 'days'}'
          ' this month';
    }
    if (month.extraJobs > 0) {
      return '${month.extraJobs} extra '
          '${month.extraJobs == 1 ? 'job' : 'jobs'} this month';
    }
    return 'Duty & extra work';
  }

  static String remittanceTileLine(RemittanceMonth month) {
    if (month.count == 0) return 'Send money home';
    final pending = month.pendingCount > 0
        ? ' · ${month.pendingCount} pending'
        : '';
    return 'Sent ${Money.format(month.sentMinor)}$pending';
  }

  static String recurringTileLine(RecurringOverview? overview) {
    if (overview == null || overview.rules.isEmpty) return 'Salary & rent';
    final attention = overview.attention;
    if (attention.length == 1) {
      return RecurringMath.pendingLabel(attention.first, overview.today);
    }
    if (attention.length > 1) return '${attention.length} waiting for you';
    final next = overview.nextFixedDue;
    if (next != null) return RecurringMath.pendingLabel(next, overview.today);
    return 'All confirmed';
  }

  static String plannerTileLine(List<PlannerTask> tasks, String today) {
    final attention = TaskPlan.attentionToday(tasks, today);
    if (attention.isEmpty) return 'Your tasks';
    final overdue = attention
        .where((t) => TaskPlan.groupOf(t, today) == TaskGroup.overdue)
        .length;
    if (overdue > 0) return '$overdue overdue';
    return '${attention.length} due today';
  }

  static String monthlyTileLine(MonthTotals totals) {
    if (totals.isEmpty) return 'Month report';
    final net = totals.netMinor;
    return 'Net ${net > 0 ? '+' : ''}${Money.format(net)}';
  }
}
