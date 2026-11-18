import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/savings_goal.dart';
import 'package:my_life_os/features/finance/domain/savings_reminder_plan.dart';

SavingsGoal goal(String name, int target, int saved, String? date) =>
    SavingsGoal(
      id: name.hashCode,
      name: name,
      targetMinor: target,
      savedMinor: saved,
      targetDate: date,
    );

void main() {
  const today = '2026-11-17';

  test('plans one combined reminder per day with fixed ids', () {
    final requests = SavingsReminderPlanner.plan(
      goals: [
        goal('House', 30000, 0, '2026-12-31'),
        goal('Car', 20000, 0, '2026-12-31'),
      ],
      today: today,
      hour: 9,
      minute: 0,
      nowMinuteOfDay: 8 * 60,
    );
    expect(requests.length, SavingsReminderPlanner.windowDays);
    expect(requests.first.id, SavingsReminderPlanner.baseId);
    expect(requests.first.date, today);
    expect(
      requests.map((r) => r.id).toSet().length,
      requests.length,
    );
    expect(requests.first.body, contains('House'));
    expect(requests.first.body, contains('Car'));
    expect(requests.first.body, contains('2 goals'));
  });

  test("skips today when the reminder time has already passed", () {
    final requests = SavingsReminderPlanner.plan(
      goals: [goal('House', 30000, 0, '2026-12-31')],
      today: today,
      hour: 9,
      minute: 0,
      nowMinuteOfDay: 10 * 60,
    );
    expect(requests.first.date, '2026-11-18');
    expect(requests.length, SavingsReminderPlanner.windowDays - 1);
  });

  test('ignores completed goals and sends nothing when none are left', () {
    final requests = SavingsReminderPlanner.plan(
      goals: [goal('Done', 5000, 5000, '2026-12-31')],
      today: today,
      hour: 9,
      minute: 0,
      nowMinuteOfDay: 0,
    );
    expect(requests, isEmpty);
  });

  test('stops reminding after the deadline and mentions overdue goals', () {
    final requests = SavingsReminderPlanner.plan(
      goals: [
        goal('Late', 5000, 0, '2026-11-10'),
        goal('Soon', 5000, 0, '2026-11-19'),
      ],
      today: today,
      hour: 9,
      minute: 0,
      nowMinuteOfDay: 0,
    );
    // Soon is still planned on 17, 18, 19 only.
    expect(requests.map((r) => r.date), ['2026-11-17', '2026-11-18', '2026-11-19']);
    expect(requests.first.body, contains('overdue'));
  });

  test('limits the lines in the message', () {
    final goals = [
      for (var i = 0; i < 8; i++) goal('Goal $i', 1000 + i, 0, '2026-12-31'),
    ];
    final request = SavingsReminderPlanner.plan(
      goals: goals,
      today: today,
      hour: 9,
      minute: 0,
      nowMinuteOfDay: 0,
    ).first;
    expect(request.body, contains('+ 3 more'));
  });

  test('allIds covers every id the planner can use', () {
    final used = SavingsReminderPlanner.baseId + SavingsReminderPlanner.windowDays - 1;
    expect(SavingsReminderPlanner.allIds, contains(used));
  });
}
