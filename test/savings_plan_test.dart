import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';
import 'package:my_life_os/features/finance/domain/savings_plan.dart';

SavingsGoal goal({
  int id = 1,
  String name = 'Goal',
  required int target,
  int saved = 0,
  String? date,
}) =>
    SavingsGoal(
      id: id,
      name: name,
      targetMinor: target,
      savedMinor: saved,
      targetDate: date,
    );

void main() {
  const today = '2026-11-17';

  group('SavingsPlan.forGoal', () {
    test('divides the remaining amount over the days left', () {
      // QAR 300 (30000) over 10 days -> QAR 30 a day.
      final plan = SavingsPlan.forGoal(
        goal(target: 30000, date: '2026-11-27'),
        today,
      );
      expect(plan.status, GoalStatus.inProgress);
      expect(plan.dailyMinor, 3000);
      expect(plan.weeklyMinor, 21000);
      expect(plan.monthlyMinor, 30000); // capped at what is left
    });

    test('rounds UP to the smallest currency unit', () {
      // 10 dirhams over 3 days = 3.33.. -> 4
      final plan = SavingsPlan.forGoal(
        goal(target: 10, date: '2026-11-20'),
        today,
      );
      expect(plan.dailyMinor, 4);
    });

    test('uses the remaining amount, not the target', () {
      final plan = SavingsPlan.forGoal(
        goal(target: 30000, saved: 20000, date: '2026-11-27'),
        today,
      );
      expect(plan.dailyMinor, 1000);
    });

    test('due today needs everything today', () {
      final plan = SavingsPlan.forGoal(
        goal(target: 5000, saved: 1000, date: today),
        today,
      );
      expect(plan.status, GoalStatus.dueToday);
      expect(plan.dailyMinor, 4000);
    });

    test('overdue goals have no targets', () {
      final plan = SavingsPlan.forGoal(
        goal(target: 5000, date: '2026-11-10'),
        today,
      );
      expect(plan.status, GoalStatus.overdue);
      expect(plan.dailyMinor, isNull);
      expect(plan.hasTargets, isFalse);
    });

    test('completed goals have no targets', () {
      final plan = SavingsPlan.forGoal(
        goal(target: 5000, saved: 5000, date: '2026-12-31'),
        today,
      );
      expect(plan.status, GoalStatus.completed);
      expect(plan.dailyMinor, isNull);
    });

    test('a goal without a deadline has no plan', () {
      final plan = SavingsPlan.forGoal(goal(target: 5000), today);
      expect(plan.status, GoalStatus.noDeadline);
      expect(plan.dailyMinor, isNull);
    });

    test('a new allocation or a new deadline recalculates the plan', () {
      final before = SavingsPlan.forGoal(
        goal(target: 30000, date: '2026-11-27'),
        today,
      );
      final saved = SavingsPlan.forGoal(
        goal(target: 30000, saved: 10000, date: '2026-11-27'),
        today,
      );
      final later = SavingsPlan.forGoal(
        goal(target: 30000, date: '2026-12-17'),
        today,
      );
      expect(before.dailyMinor, 3000);
      expect(saved.dailyMinor, 2000);
      expect(later.dailyMinor, 1000);
    });
  });

  group('SavingsSummary', () {
    test('adds up independent goals (house + car + emergency)', () {
      final summary = SavingsSummary.from([
        goal(id: 1, name: 'House', target: 30000, date: '2026-11-18'),
        goal(id: 2, name: 'Car', target: 20000, date: '2026-11-18'),
        goal(id: 3, name: 'Emergency', target: 10000, date: '2026-11-18'),
      ], today);
      expect(summary.combinedDailyMinor, 60000);
      expect(summary.totalTargetMinor, 60000);
      expect(summary.plannedGoalCount, 3);
    });

    test('completed goals are excluded from the totals', () {
      final summary = SavingsSummary.from([
        goal(id: 1, target: 10000, saved: 2500, date: '2026-11-27'),
        goal(id: 2, target: 5000, saved: 5000, date: '2026-12-31'),
      ], today);
      expect(summary.active.length, 1);
      expect(summary.completedCount, 1);
      expect(summary.totalSavedMinor, 2500);
      expect(summary.totalTargetMinor, 10000);
      expect(summary.remainingMinor, 7500);
      expect(summary.percent, 25);
      expect(summary.combinedDailyMinor, 750);
    });

    test('overdue goals count in totals but not in the daily target', () {
      final summary = SavingsSummary.from([
        goal(id: 1, target: 10000, date: '2026-11-10'),
        goal(id: 2, target: 10000, date: '2026-11-27'),
      ], today);
      expect(summary.overdueCount, 1);
      expect(summary.totalTargetMinor, 20000);
      expect(summary.combinedDailyMinor, 1000);
    });

    test('an empty list is empty and safe', () {
      final summary = SavingsSummary.from(const [], today);
      expect(summary.isEmpty, isTrue);
      expect(summary.percent, 0);
      expect(summary.progress, 0);
    });
  });
}
