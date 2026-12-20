import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/planner/domain/task.dart';
import 'package:my_life_os/features/planner/domain/task_plan.dart';

PlannerTask task({
  int id = 1,
  String title = 'Task',
  String? dueDate,
  String? dueTime,
  TaskPriority priority = TaskPriority.normal,
  bool isDone = false,
  String? completedAt,
  int? reminderMinutesBefore,
}) {
  return PlannerTask(
    id: id,
    title: title,
    dueDate: dueDate,
    dueTime: dueTime,
    priority: priority,
    isDone: isDone,
    completedAt: completedAt,
    reminderMinutesBefore: reminderMinutesBefore,
  );
}

void main() {
  const today = '2026-12-20';

  group('TaskPlan.groupOf', () {
    test('splits overdue, today, upcoming, no date and done', () {
      expect(
        TaskPlan.groupOf(task(dueDate: '2026-12-19'), today),
        TaskGroup.overdue,
      );
      expect(
        TaskPlan.groupOf(task(dueDate: '2026-12-20'), today),
        TaskGroup.today,
      );
      expect(
        TaskPlan.groupOf(task(dueDate: '2026-12-21'), today),
        TaskGroup.upcoming,
      );
      expect(TaskPlan.groupOf(task(), today), TaskGroup.noDate);
      expect(
        TaskPlan.groupOf(
          task(
            dueDate: '2026-12-19',
            isDone: true,
            completedAt: '2026-12-20T01:00:00Z',
          ),
          today,
        ),
        TaskGroup.done,
      );
    });

    test('a task due today stays in Today even after its time', () {
      // Grouping is by date only, so the day list never changes under
      // the person during the day.
      expect(
        TaskPlan.groupOf(task(dueDate: today, dueTime: '05:00'), today),
        TaskGroup.today,
      );
    });
  });

  group('TaskPlan.grouped', () {
    test('omits empty groups and sorts urgent work first', () {
      final groups = TaskPlan.grouped([
        task(id: 1, title: 'Someday'),
        task(id: 2, title: 'Evening', dueDate: today, dueTime: '19:00'),
        task(id: 3, title: 'Duty', dueDate: today, dueTime: '05:00'),
        task(
          id: 4,
          title: 'No time, high',
          dueDate: today,
          priority: TaskPriority.high,
        ),
        task(id: 5, title: 'Old', dueDate: '2026-12-18'),
        task(id: 6, title: 'Older', dueDate: '2026-12-17'),
        task(
          id: 7,
          title: 'Finished',
          isDone: true,
          completedAt: '2026-12-20T02:00:00Z',
        ),
      ], today);

      expect(groups.keys, [
        TaskGroup.overdue,
        TaskGroup.today,
        TaskGroup.noDate,
        TaskGroup.done,
      ]);
      // Overdue: oldest first. Today: earliest time first, no-time last.
      expect(groups[TaskGroup.overdue]!.map((t) => t.id), [6, 5]);
      expect(groups[TaskGroup.today]!.map((t) => t.id), [3, 2, 4]);
    });

    test('same time: higher priority first', () {
      final groups = TaskPlan.grouped([
        task(id: 1, dueDate: today, dueTime: '19:00'),
        task(
          id: 2,
          dueDate: today,
          dueTime: '19:00',
          priority: TaskPriority.high,
        ),
        task(
          id: 3,
          dueDate: today,
          dueTime: '19:00',
          priority: TaskPriority.low,
        ),
      ], today);
      expect(groups[TaskGroup.today]!.map((t) => t.id), [2, 1, 3]);
    });

    test('done: most recently finished first', () {
      final groups = TaskPlan.grouped([
        task(id: 1, isDone: true, completedAt: '2026-12-19T10:00:00Z'),
        task(id: 2, isDone: true, completedAt: '2026-12-20T10:00:00Z'),
      ], today);
      expect(groups[TaskGroup.done]!.map((t) => t.id), [2, 1]);
    });
  });

  group('TaskPlan.attentionToday', () {
    test('is overdue then today, open tasks only', () {
      final attention = TaskPlan.attentionToday([
        task(id: 1, dueDate: today),
        task(id: 2, dueDate: '2026-12-19'),
        task(id: 3, dueDate: '2026-12-25'),
        task(
          id: 4,
          dueDate: today,
          isDone: true,
          completedAt: '2026-12-20T01:00:00Z',
        ),
        task(id: 5),
      ], today);
      expect(attention.map((t) => t.id), [2, 1]);
    });
  });

  group('TaskPlan.dueLabel / timeLabel', () {
    test('labels relative days and adds the time', () {
      expect(TaskPlan.dueLabel(task(dueDate: today), today), 'Today');
      expect(
        TaskPlan.dueLabel(task(dueDate: today, dueTime: '05:00'), today),
        'Today · 5:00 AM',
      );
      expect(TaskPlan.dueLabel(task(dueDate: '2026-12-21'), today), 'Tomorrow');
      expect(
        TaskPlan.dueLabel(task(dueDate: '2026-12-19'), today),
        'Yesterday',
      );
      expect(TaskPlan.dueLabel(task(dueDate: '2026-12-25'), today), '25 Dec');
      expect(
        TaskPlan.dueLabel(task(dueDate: '2027-01-05'), today),
        '5 Jan 2027',
      );
      expect(TaskPlan.dueLabel(task(), today), isNull);
    });

    test('formats 24-hour times as 12-hour', () {
      expect(TaskPlan.timeLabel('00:30'), '12:30 AM');
      expect(TaskPlan.timeLabel('12:00'), '12:00 PM');
      expect(TaskPlan.timeLabel('17:05'), '5:05 PM');
      expect(TaskPlan.timeLabel('23:59'), '11:59 PM');
      expect(TaskPlan.timeCode(5, 0), '05:00');
      expect(TaskPlan.timeCode(17, 5), '17:05');
    });
  });

  group('TaskPlan.reminderAt', () {
    test('subtracts the offset from the due moment', () {
      final duty = task(
        dueDate: '2026-12-21',
        dueTime: '05:00',
        reminderMinutesBefore: 60,
      );
      expect(TaskPlan.reminderAt(duty), DateTime(2026, 12, 21, 4, 0));

      final dayBefore = task(
        dueDate: '2026-12-21',
        dueTime: '05:00',
        reminderMinutesBefore: 1440,
      );
      expect(TaskPlan.reminderAt(dayBefore), DateTime(2026, 12, 20, 5, 0));

      final atTime = task(
        dueDate: '2026-12-21',
        dueTime: '19:30',
        reminderMinutesBefore: 0,
      );
      expect(TaskPlan.reminderAt(atTime), DateTime(2026, 12, 21, 19, 30));
    });

    test('no reminder without date, time, offset, or when done', () {
      expect(
        TaskPlan.reminderAt(task(dueDate: today, dueTime: '05:00')),
        isNull,
      );
      expect(
        TaskPlan.reminderAt(task(dueDate: today, reminderMinutesBefore: 15)),
        isNull,
      );
      expect(
        TaskPlan.reminderAt(task(dueTime: '05:00', reminderMinutesBefore: 15)),
        isNull,
      );
      expect(
        TaskPlan.reminderAt(
          task(
            dueDate: today,
            dueTime: '05:00',
            reminderMinutesBefore: 15,
            isDone: true,
            completedAt: '2026-12-20T01:00:00Z',
          ),
        ),
        isNull,
      );
    });
  });

  group('TaskReminderPlanner.plan', () {
    final now = DateTime(2026, 12, 20, 6, 30);

    test('schedules future reminders in time order with task ids range', () {
      final requests = TaskReminderPlanner.plan(
        tasks: [
          task(
            id: 1,
            title: 'Evening laptop work',
            dueDate: today,
            dueTime: '19:00',
            reminderMinutesBefore: 15,
          ),
          task(
            id: 2,
            title: 'Duty',
            dueDate: '2026-12-21',
            dueTime: '05:00',
            reminderMinutesBefore: 60,
          ),
        ],
        now: now,
      );

      expect(requests, hasLength(2));
      expect(requests[0].id, TaskReminderPlanner.baseId);
      expect(requests[0].date, today);
      expect(requests[0].hour, 18);
      expect(requests[0].minute, 45);
      expect(requests[0].body, contains('Evening laptop work'));
      expect(requests[0].channelId, TaskReminderPlanner.channelId);
      expect(requests[1].id, TaskReminderPlanner.baseId + 1);
      expect(requests[1].date, '2026-12-21');
      expect(requests[1].hour, 4);
      // Never inside the savings reminder id range (910000-910029).
      expect(requests.every((r) => r.id >= 920000 && r.id < 920100), isTrue);
    });

    test('never schedules a reminder in the past', () {
      final requests = TaskReminderPlanner.plan(
        tasks: [
          task(
            id: 1,
            dueDate: today,
            dueTime: '05:00',
            reminderMinutesBefore: 60,
          ),
          task(
            id: 2,
            dueDate: today,
            dueTime: '06:30',
            reminderMinutesBefore: 0,
          ),
        ],
        now: now,
      );
      expect(requests, isEmpty);
    });

    test('caps at the id range size, nearest first', () {
      final many = [
        for (var i = 0; i < 150; i++)
          task(
            id: i + 1,
            title: 'Task $i',
            dueDate: '2026-12-21',
            dueTime: '05:00',
            reminderMinutesBefore: 0,
          ),
      ];
      final requests = TaskReminderPlanner.plan(tasks: many, now: now);
      expect(requests, hasLength(TaskReminderPlanner.maxScheduled));
      expect(requests.last.id, TaskReminderPlanner.baseId + 99);
    });
  });
}
