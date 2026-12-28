import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/database/migration_checks.dart';
import 'package:my_life_os/core/database/migrations.dart';
import 'package:my_life_os/features/backup/domain/backup_file.dart';
import 'package:my_life_os/features/planner/domain/task.dart';
import 'package:my_life_os/features/planner/domain/task_plan.dart';
import 'package:my_life_os/features/planner/domain/task_repeat.dart';
import 'package:my_life_os/features/planner/presentation/screens/task_form_screen.dart';

PlannerTask task({
  String? dueDate = '2026-12-24',
  String? dueTime = '05:00',
  TaskRepeat repeat = TaskRepeat.daily,
  int interval = 1,
  String? until,
  int? maxCount,
  int? anchor,
  int occurrence = 1,
  bool reminderDaily = false,
  bool isDone = false,
}) {
  return PlannerTask(
    id: 1,
    title: 'Duty',
    dueDate: dueDate,
    dueTime: dueTime,
    priority: TaskPriority.normal,
    isDone: isDone,
    repeat: repeat,
    repeatInterval: interval,
    repeatUntilDate: until,
    repeatMaxCount: maxCount,
    repeatAnchorDay: anchor,
    seriesId: 1,
    occurrenceNumber: occurrence,
    reminderDaily: reminderDaily,
  );
}

void main() {
  group('TaskRepeatPlan.advance', () {
    test('daily and weekly with interval', () {
      expect(TaskRepeatPlan.advance('2026-12-24', task()), '2026-12-25');
      expect(
        TaskRepeatPlan.advance('2026-12-24', task(interval: 3)),
        '2026-12-27',
      );
      expect(
        TaskRepeatPlan.advance(
          '2026-12-24',
          task(repeat: TaskRepeat.weekly, interval: 2),
        ),
        '2027-01-07',
      );
    });

    test('monthly clamps then returns to anchor day', () {
      final monthly = task(repeat: TaskRepeat.monthly, anchor: 31);
      expect(TaskRepeatPlan.advance('2027-01-31', monthly), '2027-02-28');
      expect(TaskRepeatPlan.advance('2027-02-28', monthly), '2027-03-31');
      expect(TaskRepeatPlan.advance('2028-01-31', monthly), '2028-02-29');
    });

    test('yearly leap day clamps and returns', () {
      final yearly = task(repeat: TaskRepeat.yearly, anchor: 29);
      expect(TaskRepeatPlan.advance('2028-02-29', yearly), '2029-02-28');
      expect(TaskRepeatPlan.advance('2029-02-28', yearly), '2030-02-28');
      expect(TaskRepeatPlan.advance('2031-02-28', yearly), '2032-02-29');
    });
  });

  group('nextAfterCompletion', () {
    test('on the day and early completion give the normal next slot', () {
      expect(
        TaskRepeatPlan.nextAfterCompletion(task(), '2026-12-24')?.dueDate,
        '2026-12-25',
      );
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(dueDate: '2026-12-26'),
          '2026-12-24',
        )?.dueDate,
        '2026-12-27',
      );
    });

    test('late completion skips missed slots, counting the steps', () {
      final next = TaskRepeatPlan.nextAfterCompletion(task(), '2026-12-28');
      expect(next?.dueDate, '2026-12-29');
      expect(next?.steps, 5);
    });

    test('never ends by default (Somity-style)', () {
      final next = TaskRepeatPlan.nextAfterCompletion(
        task(repeat: TaskRepeat.monthly, anchor: 24, occurrence: 500),
        '2026-12-24',
      );
      expect(next?.dueDate, '2027-01-24');
    });

    test('end on date is inclusive', () {
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(until: '2026-12-25'),
          '2026-12-24',
        )?.dueDate,
        '2026-12-25',
      );
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(until: '2026-12-24'),
          '2026-12-24',
        ),
        isNull,
      );
    });

    test('end after N occurrences, skipped slots count', () {
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(maxCount: 3, occurrence: 2),
          '2026-12-24',
        )?.dueDate,
        '2026-12-25',
      );
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(maxCount: 3, occurrence: 3),
          '2026-12-24',
        ),
        isNull,
      );
      // Late: slots 2..5 passed, so a 4-time series is finished.
      expect(
        TaskRepeatPlan.nextAfterCompletion(task(maxCount: 4), '2026-12-28'),
        isNull,
      );
    });

    test('no repeat or no due date gives no next', () {
      expect(
        TaskRepeatPlan.nextAfterCompletion(
          task(repeat: TaskRepeat.none),
          '2026-12-24',
        ),
        isNull,
      );
      expect(
        TaskRepeatPlan.nextAfterCompletion(task(dueDate: null), '2026-12-24'),
        isNull,
      );
    });
  });

  group('daily reminder planning', () {
    test('starts on due date at due time, 14 future days', () {
      final ats = TaskReminderPlanner.dailyReminderAts(
        task(dueDate: '2026-12-26', reminderDaily: true),
        DateTime(2026, 12, 24, 19),
      );
      expect(ats.length, TaskReminderPlanner.dailyReminderDays);
      expect(ats.first, DateTime(2026, 12, 26, 5));
      expect(ats.last, DateTime(2027, 1, 8, 5));
    });

    test('overdue task: today if time is ahead, else tomorrow', () {
      final overdue = task(dueDate: '2026-12-20', reminderDaily: true);
      expect(
        TaskReminderPlanner.dailyReminderAts(
          overdue,
          DateTime(2026, 12, 24, 4),
        ).first,
        DateTime(2026, 12, 24, 5),
      );
      expect(
        TaskReminderPlanner.dailyReminderAts(
          overdue,
          DateTime(2026, 12, 24, 6),
        ).first,
        DateTime(2026, 12, 25, 5),
      );
    });

    test('done or not daily gives nothing; plan includes daily tasks', () {
      expect(
        TaskReminderPlanner.dailyReminderAts(
          task(reminderDaily: true, isDone: true),
          DateTime(2026, 12, 24),
        ),
        isEmpty,
      );
      final requests = TaskReminderPlanner.plan(
        tasks: [task(reminderDaily: true)],
        now: DateTime(2026, 12, 24, 4),
      );
      expect(requests.length, TaskReminderPlanner.dailyReminderDays);
      expect(requests.first.date, '2026-12-24');
      expect(requests.first.hour, 5);
    });
  });

  test('migration v10 shape check accepts real SQL', () {
    expect(Migrations.latestVersion, greaterThanOrEqualTo(10));
    final v10 = Migrations.all.firstWhere((m) => m.version == 10);
    final tasksSql =
        'CREATE TABLE tasks (id INTEGER, ${v10.statements.where((s) => s.contains('ADD COLUMN')).map((s) => s.split('ADD COLUMN').last.trim()).join(', ')})';
    expect(MigrationChecks.isTaskRepeatV10Shape(tasksSql), isTrue);
    expect(
      MigrationChecks.isTaskRepeatV10Shape(
        tasksSql.replaceAll("'yearly'", "'hourly'"),
      ),
      isFalse,
    );
  });

  group('backup repeat fields', () {
    Map<String, Object?> backupWithTask(Map<String, Object?> taskRow) {
      return {
        'app': 'My Life OS',
        'backup_format_version': 1,
        'database_schema_version': 10,
        'exported_at': '2026-12-24T00:00:00Z',
        'tables': {
          'app_settings': <Object?>[],
          'accounts': <Object?>[],
          'categories': <Object?>[],
          'transactions': <Object?>[],
          'budgets': <Object?>[],
          'savings_goals': <Object?>[],
          'savings_allocations': <Object?>[],
          'remittances': <Object?>[],
          'tasks': [taskRow],
          'work_jobs': <Object?>[],
          'work_entries': <Object?>[],
          'work_receipts': <Object?>[],
          'recurring_rules': <Object?>[],
          'recurring_occurrences': <Object?>[],
        },
      };
    }

    Map<String, Object?> baseRow() => {
      'id': 1,
      'title': 'Duty',
      'note': null,
      'due_date': '2026-12-24',
      'due_time': '05:00',
      'priority': 'normal',
      'is_done': 0,
      'completed_at': null,
      'reminder_minutes_before': null,
      'created_at': '2026-12-24T00:00:00Z',
      'updated_at': '2026-12-24T00:00:00Z',
    };

    test('v10 repeat row round-trips through decode', () {
      final row = baseRow()
        ..addAll({
          'reminder_daily': 1,
          'repeat_kind': 'monthly',
          'repeat_interval': 1,
          'repeat_until_date': null,
          'repeat_max_count': null,
          'repeat_anchor_day': 31,
          'series_id': 1,
          'occurrence_number': 3,
        });
      final data = BackupFile.decode(
        jsonEncode(backupWithTask(row)),
        appSchemaVersion: 10,
      );
      expect(data.tables['tasks']!.single['repeat_kind'], 'monthly');
      expect(data.tables['tasks']!.single['occurrence_number'], 3);
    });

    test('older backup without repeat columns still decodes', () {
      final data = BackupFile.decode(
        jsonEncode(backupWithTask(baseRow())),
        appSchemaVersion: 10,
      );
      expect(data.tables['tasks']!.length, 1);
    });

    test('poisoned repeat rows are refused', () {
      for (final bad in [
        {'repeat_kind': 'hourly'},
        {'repeat_kind': 'daily', 'repeat_interval': 0},
        {'repeat_kind': 'daily', 'repeat_anchor_day': 32},
        {
          'repeat_kind': 'daily',
          'repeat_until_date': '2027-01-01',
          'repeat_max_count': 5,
        },
        {'reminder_daily': 2},
      ]) {
        final row = baseRow()..addAll(bad);
        expect(
          () => BackupFile.decode(
            jsonEncode(backupWithTask(row)),
            appSchemaVersion: 10,
          ),
          throwsA(isA<BackupException>()),
          reason: '$bad',
        );
      }
    });
  });

  testWidgets('task form shows Repeat section at 360px dark large font', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: ThemeData.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: TaskFormScreen(task: task(reminderDaily: true)),
        ),
      ),
    );
    for (var i = 0; i < 6 && find.text('Never ends').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();
    }
    expect(find.text('Repeat'), findsWidgets);
    expect(find.text('Daily'), findsWidgets);
    expect(find.text('Never ends'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
