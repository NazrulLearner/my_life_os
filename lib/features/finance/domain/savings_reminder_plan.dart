import '../../../core/utils/app_dates.dart';
import '../../../core/utils/money.dart';
import '../../../shared/services/reminder_scheduler.dart';
import 'savings_goal.dart';
import 'savings_plan.dart';

/// Decides WHAT the daily savings reminders say and WHEN they appear.
///
/// One combined notification per day (never one per goal), planned for the
/// next [windowDays] days. The app plans them again whenever it opens or a
/// goal changes, so the amounts stay up to date.
///
/// For a future day the amount is what you would need THAT day if you save
/// nothing more before then (so it can only go up, never be too low).
class SavingsReminderPlanner {
  SavingsReminderPlanner._();

  /// All savings reminders use ids from [baseId] up to [baseId] + [idCount].
  /// Cancelling that range removes savings reminders and nothing else.
  static const int baseId = 910000;
  static const int idCount = 30;
  static const int windowDays = 14;
  static const int maxGoalLines = 5;

  static List<int> get allIds => [for (var i = 0; i < idCount; i++) baseId + i];

  /// [goals] = every non-archived goal. [today] is 'YYYY-MM-DD'.
  /// [nowMinuteOfDay] = minutes since midnight now (so that today's reminder
  /// is skipped when its time has already passed).
  static List<ReminderRequest> plan({
    required List<SavingsGoal> goals,
    required String today,
    required int hour,
    required int minute,
    required int nowMinuteOfDay,
  }) {
    final requests = <ReminderRequest>[];
    for (var offset = 0; offset < windowDays; offset++) {
      if (offset == 0 && nowMinuteOfDay >= hour * 60 + minute) continue;

      final date = AppDates.addDays(today, offset);
      final message = _messageFor(goals, date);
      if (message == null) continue;

      requests.add(
        ReminderRequest(
          id: baseId + offset,
          date: date,
          hour: hour,
          minute: minute,
          title: message.title,
          body: message.body,
        ),
      );
    }
    return requests;
  }

  /// The notification for one day, or null when there is nothing to save.
  static ({String title, String body})? _messageFor(
    List<SavingsGoal> goals,
    String date,
  ) {
    final lines = <({String name, int daily, bool dueToday})>[];
    var overdue = 0;

    for (final goal in goals) {
      if (goal.isCompleted) continue;
      final deadline = goal.targetDate;
      if (deadline == null) continue;

      final daysLeft = AppDates.daysBetween(date, deadline);
      if (daysLeft < 0) {
        overdue++;
        continue;
      }
      final daily = SavingsPlan.dailyTarget(goal.remainingMinor, daysLeft);
      if (daily == null) continue;
      lines.add((name: goal.name, daily: daily, dueToday: daysLeft == 0));
    }

    if (lines.isEmpty) return null;
    lines.sort((a, b) => b.daily.compareTo(a.daily));

    final total = lines.fold<int>(0, (sum, line) => sum + line.daily);
    final count = lines.length;
    final body = StringBuffer(
      'Across $count ${count == 1 ? 'goal' : 'goals'}:',
    );
    for (final line in lines.take(maxGoalLines)) {
      body.write('\n• ${line.name}: ${Money.format(line.daily)}');
      if (line.dueToday) body.write(' (due today)');
    }
    if (count > maxGoalLines) {
      body.write('\n+ ${count - maxGoalLines} more');
    }
    if (overdue > 0) {
      body.write(
        '\n$overdue overdue ${overdue == 1 ? 'goal needs' : 'goals need'} a new deadline.',
      );
    }

    return (
      title: "Today's savings target: ${Money.format(total)}",
      body: body.toString(),
    );
  }
}
