import '../../../core/utils/app_dates.dart';

/// Something you save money for, with how much is already set aside.
/// "Saved" is calculated from the allocations, never stored.
class SavingsGoal {
  const SavingsGoal({
    required this.id,
    required this.name,
    required this.targetMinor,
    required this.savedMinor,
    this.targetDate,
    this.note,
    this.isArchived = false,
  });

  final int id;
  final String name;
  final int targetMinor;

  /// Money set aside for this goal in all accounts together.
  final int savedMinor;

  /// 'YYYY-MM-DD', or null when the goal has no deadline.
  final String? targetDate;
  final String? note;

  /// Archived goals are hidden from the Savings list but stay findable
  /// in the Archived section, where they can be unarchived or deleted.
  final bool isArchived;

  int get remainingMinor =>
      savedMinor >= targetMinor ? 0 : targetMinor - savedMinor;
  bool get isCompleted => savedMinor >= targetMinor;

  /// 0.0 to 1.0 for a progress bar (never more than full).
  double get progress {
    if (targetMinor <= 0) return 0;
    return (savedMinor / targetMinor).clamp(0.0, 1.0);
  }

  /// Whole percent. Can be above 100 when you save more than the target.
  int get percent {
    if (targetMinor <= 0) return 0;
    return (savedMinor * 100) ~/ targetMinor;
  }

  /// Days from [today] to the target date (negative = date has passed),
  /// or null without a target date. [today] is 'YYYY-MM-DD'.
  int? daysLeft(String today) {
    final date = targetDate;
    if (date == null) return null;
    return AppDates.daysBetween(today, date);
  }

  /// Short text such as "12 days left" or "Overdue by 3 days".
  /// Null when there is nothing to say (no date, or the goal is completed).
  String? deadlineLabel(String today) {
    final days = daysLeft(today);
    if (days == null || isCompleted) return null;
    if (days > 1) return '$days days left';
    if (days == 1) return '1 day left';
    if (days == 0) return 'Due today';
    if (days == -1) return 'Overdue by 1 day';
    return 'Overdue by ${-days} days';
  }

  bool isOverdue(String today) {
    final days = daysLeft(today);
    return days != null && days < 0 && !isCompleted;
  }
}

/// One record in a goal's history: money set aside (+) or taken out (-).
class SavingsAllocation {
  const SavingsAllocation({
    required this.id,
    required this.goalId,
    required this.accountId,
    required this.accountName,
    required this.amountMinor,
    required this.occurredOn,
    this.note,
  });

  final int id;
  final int goalId;
  final int accountId;
  final String accountName;

  /// Positive = set aside, negative = taken out.
  final int amountMinor;
  final String occurredOn;
  final String? note;

  bool get isRelease => amountMinor < 0;
  int get absoluteMinor => amountMinor < 0 ? -amountMinor : amountMinor;
}

/// How much of a goal is set aside in one account.
class GoalAccountSaved {
  const GoalAccountSaved({
    required this.accountId,
    required this.accountName,
    required this.savedMinor,
  });

  final int accountId;
  final String accountName;
  final int savedMinor;
}

/// Everything the goal screen needs in one piece.
class GoalDetail {
  const GoalDetail({
    required this.goal,
    required this.allocations,
    required this.byAccount,
  });

  final SavingsGoal goal;
  final List<SavingsAllocation> allocations;
  final List<GoalAccountSaved> byAccount;
}
