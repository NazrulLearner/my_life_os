import 'savings_goal.dart';

/// Where a goal stands compared with its deadline.
enum GoalStatus { completed, overdue, dueToday, inProgress, noDeadline }

/// How much you need to save per day / week / month to reach a goal on time.
///
/// These are PLANNING figures only. Nothing here moves or deducts money.
/// All amounts are whole minor units (QAR 12.50 = 1250), rounded UP so that
/// following the plan always reaches the target by the deadline.
class SavingsPlan {
  const SavingsPlan({
    required this.status,
    this.daysLeft,
    this.dailyMinor,
    this.weeklyMinor,
    this.monthlyMinor,
  });

  final GoalStatus status;

  /// Days from today to the deadline (negative = overdue), or null.
  final int? daysLeft;

  /// Null when there is nothing to plan (completed, overdue, no deadline).
  final int? dailyMinor;
  final int? weeklyMinor;
  final int? monthlyMinor;

  bool get hasTargets => dailyMinor != null;

  /// Short text for the status chip.
  String get statusLabel {
    switch (status) {
      case GoalStatus.completed:
        return 'Completed';
      case GoalStatus.overdue:
        return 'Overdue';
      case GoalStatus.dueToday:
        return 'Due today';
      case GoalStatus.inProgress:
        return 'On plan';
      case GoalStatus.noDeadline:
        return 'Needs a deadline';
    }
  }

  /// Integer division that rounds UP: ceilDiv(7500000, 250) = 30000,
  /// ceilDiv(10, 3) = 4.
  static int ceilDiv(int amount, int divisor) {
    assert(divisor > 0);
    return (amount + divisor - 1) ~/ divisor;
  }

  /// The amount to save per day: remaining / days left, rounded up.
  ///
  /// A deadline TODAY counts as 1 day (everything is needed today).
  /// Returns null when nothing is needed (remaining <= 0) or the deadline
  /// has passed ([daysLeft] < 0).
  static int? dailyTarget(int remainingMinor, int daysLeft) {
    if (remainingMinor <= 0 || daysLeft < 0) return null;
    final days = daysLeft == 0 ? 1 : daysLeft;
    return ceilDiv(remainingMinor, days);
  }

  /// Works out the plan for [goal]. [today] is 'YYYY-MM-DD'.
  static SavingsPlan forGoal(SavingsGoal goal, String today) {
    final days = goal.daysLeft(today);

    if (goal.isCompleted) {
      return SavingsPlan(status: GoalStatus.completed, daysLeft: days);
    }
    if (days == null) {
      return const SavingsPlan(status: GoalStatus.noDeadline);
    }
    if (days < 0) {
      return SavingsPlan(status: GoalStatus.overdue, daysLeft: days);
    }

    final remaining = goal.remainingMinor;
    final daily = dailyTarget(remaining, days)!;
    return SavingsPlan(
      status: days == 0 ? GoalStatus.dueToday : GoalStatus.inProgress,
      daysLeft: days,
      dailyMinor: daily,
      // Weekly = daily x 7 and monthly = daily x 30, but you never need
      // more than what is left.
      weeklyMinor: _capped(daily * 7, remaining),
      monthlyMinor: _capped(daily * 30, remaining),
    );
  }

  static int _capped(int value, int max) => value > max ? max : value;
}

/// A goal together with its plan.
class GoalWithPlan {
  const GoalWithPlan(this.goal, this.plan);

  final SavingsGoal goal;
  final SavingsPlan plan;
}

/// The whole Savings Dashboard in numbers.
///
/// ACTIVE goals = goals that are not archived and not yet completed.
/// Only active goals count in the totals and in the combined daily target.
/// Completed goals are listed separately. Archived goals never appear.
/// A goal that is overdue or has no deadline is counted in the totals but
/// has no daily target, so it adds nothing to the combined daily target.
class SavingsSummary {
  const SavingsSummary({required this.active, required this.completed});

  /// [goals] = every non-archived goal. [today] is 'YYYY-MM-DD'.
  factory SavingsSummary.from(List<SavingsGoal> goals, String today) {
    final active = <GoalWithPlan>[];
    final completed = <GoalWithPlan>[];
    for (final goal in goals) {
      final item = GoalWithPlan(goal, SavingsPlan.forGoal(goal, today));
      (goal.isCompleted ? completed : active).add(item);
    }
    active.sort(_byUrgency);
    completed.sort((a, b) => a.goal.name.toLowerCase().compareTo(b.goal.name.toLowerCase()));
    return SavingsSummary(active: active, completed: completed);
  }

  final List<GoalWithPlan> active;
  final List<GoalWithPlan> completed;

  bool get isEmpty => active.isEmpty && completed.isEmpty;

  int get totalSavedMinor =>
      active.fold<int>(0, (sum, item) => sum + item.goal.savedMinor);
  int get totalTargetMinor =>
      active.fold<int>(0, (sum, item) => sum + item.goal.targetMinor);
  int get remainingMinor =>
      active.fold<int>(0, (sum, item) => sum + item.goal.remainingMinor);

  /// Whole percent of the active goals' targets that is saved.
  int get percent {
    final target = totalTargetMinor;
    if (target <= 0) return 0;
    return (totalSavedMinor * 100) ~/ target;
  }

  double get progress {
    final target = totalTargetMinor;
    if (target <= 0) return 0;
    return (totalSavedMinor / target).clamp(0.0, 1.0);
  }

  /// The sum of every active goal's own daily target.
  int get combinedDailyMinor =>
      active.fold<int>(0, (sum, item) => sum + (item.plan.dailyMinor ?? 0));

  /// How many goals add to the combined daily target.
  int get plannedGoalCount =>
      active.where((item) => item.plan.hasTargets).length;

  int get overdueCount =>
      active.where((item) => item.plan.status == GoalStatus.overdue).length;
  int get noDeadlineCount =>
      active.where((item) => item.plan.status == GoalStatus.noDeadline).length;

  int get completedCount => completed.length;
  int get completedSavedMinor =>
      completed.fold<int>(0, (sum, item) => sum + item.goal.savedMinor);

  /// Overdue first, then the nearest deadline, goals without a deadline last.
  static int _byUrgency(GoalWithPlan a, GoalWithPlan b) {
    int rank(GoalWithPlan item) => item.plan.status == GoalStatus.overdue
        ? 0
        : item.plan.status == GoalStatus.noDeadline
            ? 2
            : 1;
    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    final aDate = a.goal.targetDate ?? '';
    final bDate = b.goal.targetDate ?? '';
    final byDate = aDate.compareTo(bDate);
    if (byDate != 0) return byDate;
    return a.goal.name.toLowerCase().compareTo(b.goal.name.toLowerCase());
  }
}
