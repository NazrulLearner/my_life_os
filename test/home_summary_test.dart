import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/dashboard/domain/dashboard_stats.dart';
import 'package:my_life_os/features/dashboard/domain/home_summary.dart';
import 'package:my_life_os/features/dashboard/presentation/widgets/home_simple_widgets.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';
import 'package:my_life_os/features/planner/domain/task.dart';
import 'package:my_life_os/features/recurring/domain/recurring.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';

PlannerTask task(int id, String? due, {bool done = false}) => PlannerTask(
  id: id,
  title: 'Task $id',
  priority: TaskPriority.normal,
  isDone: done,
  dueDate: due,
);

RecurringOverview overview({
  required String today,
  List<RecurringItem> pending = const [],
  List<RecurringRule> rules = const [],
}) => RecurringOverview(
  rules: rules,
  pending: pending,
  currentByRuleId: const {},
  today: today,
);

RecurringItem rent(String period) => RecurringItem(
  rule: const RecurringRule(
    id: 1,
    kind: TransactionType.expense,
    title: 'Room rent',
    amountMinor: 50000,
    accountId: 1,
    categoryId: 1,
    dayOfMonth: 10,
  ),
  occurrence: RecurringOccurrence(
    id: 1,
    ruleId: 1,
    period: period,
    status: OccurrenceStatus.pending,
  ),
);

void main() {
  const today = '2026-12-22';

  group('Today lines', () {
    test('nothing needs attention: no lines (calm card)', () {
      final lines = HomeSummary.todayLines(
        tasks: [task(1, '2026-12-25'), task(2, today, done: true)],
        recurring: overview(today: today),
        workEntries: const [],
        today: today,
      );
      expect(lines, isEmpty);
    });

    test('tasks, overdue rent and duty each get one short line', () {
      final lines = HomeSummary.todayLines(
        tasks: [task(1, today), task(2, '2026-12-20')],
        recurring: overview(
          today: today,
          rules: [rent('2026-12').rule],
          pending: [rent('2026-12')],
        ),
        workEntries: const [
          WorkEntry(
            id: 1,
            kind: WorkKind.duty,
            workDate: today,
            basicMinutes: 600,
            overtimeMinutes: 60,
            receivedMinor: 0,
          ),
        ],
        today: today,
      );
      expect(lines.map((l) => l.text), [
        '1 task today · 1 overdue',
        'Room rent overdue by 12 days',
        'Duty done · 10 h + 1 h overtime',
      ]);
      expect(lines[0].urgent, isTrue);
      expect(lines[1].urgent, isTrue);
      expect(lines[2].urgent, isFalse);
    });

    test('rent due soon is not urgent; many waiting are capped', () {
      final lines = HomeSummary.todayLines(
        tasks: const [],
        recurring: overview(
          today: '2026-12-07',
          rules: [rent('2026-12').rule],
          pending: [rent('2026-12')],
        ),
        workEntries: const [],
        today: '2026-12-07',
      );
      expect(lines.single.text, 'Room rent due in 3 days');
      expect(lines.single.urgent, isFalse);
    });
  });

  group('Tile lines use real data, never fake zeros', () {
    test('empty areas get plain descriptors', () {
      expect(
        HomeSummary.workTileLine(
          month: WorkMonthSummary.from(const [], '2026-12'),
          totalOwedMinor: 0,
        ),
        'Duty & extra work',
      );
      expect(
        HomeSummary.remittanceTileLine(
          month: const RemittanceMonth(
            count: 0,
            sentMinor: 0,
            feeMinor: 0,
            receivedMinor: 0,
            pendingCount: 0,
          ),
        ),
        'Send money home',
      );
      expect(HomeSummary.recurringTileLine(null), 'Salary & rent');
      expect(HomeSummary.plannerTileLine(const [], today), 'Your tasks');
      expect(
        HomeSummary.monthlyTileLine(
          const MonthTotals(incomeMinor: 0, expenseMinor: 0),
        ),
        'Month report',
      );
    });

    test('live summaries', () {
      expect(
        HomeSummary.workTileLine(
          month: WorkMonthSummary.from(const [], '2026-12'),
          totalOwedMinor: 17000,
        ),
        'Owed QAR 170.00',
      );
      expect(
        HomeSummary.remittanceTileLine(
          month: const RemittanceMonth(
            count: 2,
            sentMinor: 100000,
            feeMinor: 1500,
            receivedMinor: 0,
            pendingCount: 1,
          ),
        ),
        'Sent QAR 1,000.00 · 1 pending',
      );
      expect(
        HomeSummary.recurringTileLine(
          overview(
            today: '2026-12-07',
            rules: [rent('2026-12').rule],
            pending: [rent('2026-12')],
          ),
        ),
        'Room rent due in 3 days',
      );
      expect(
        HomeSummary.plannerTileLine([task(1, '2026-12-20')], today),
        '1 overdue',
      );
      expect(
        HomeSummary.monthlyTileLine(
          const MonthTotals(incomeMinor: 300000, expenseMinor: 120000),
        ),
        'Net +QAR 1,800.00',
      );
    });
  });

  group('Home widgets', () {
    Widget wrap(Widget child, {double textScale = 1, bool dark = false}) {
      return MaterialApp(
        theme: dark ? ThemeData.dark() : ThemeData.light(),
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: child,
            ),
          ),
        ),
      );
    }

    testWidgets('Today card: calm when empty, lines when not', (tester) async {
      await tester.pumpWidget(
        wrap(HomeTodayCard(lines: const [], onOpen: (_) {})),
      );
      expect(find.text('All clear today'), findsOneWidget);

      TodayKind? opened;
      await tester.pumpWidget(
        wrap(
          HomeTodayCard(
            lines: const [
              TodayLine(TodayKind.task, '2 tasks today'),
              TodayLine(TodayKind.recurring, 'Room rent overdue', urgent: true),
            ],
            onOpen: (kind) => opened = kind,
          ),
        ),
      );
      expect(find.text('2 tasks today'), findsOneWidget);
      await tester.tap(find.text('Room rent overdue'));
      expect(opened, TodayKind.recurring);
    });

    testWidgets('More tiles + quick actions fit dark mode, large font', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var taps = 0;
      await tester.pumpWidget(
        wrap(
          Column(
            children: [
              HomeQuickActions(
                items: [
                  HomeQuickAction(
                    Icons.arrow_upward,
                    'Expense',
                    Colors.red,
                    () => taps++,
                  ),
                  HomeQuickAction(
                    Icons.arrow_downward,
                    'Income',
                    Colors.green,
                    () {},
                  ),
                  HomeQuickAction(
                    Icons.add_task_outlined,
                    'Task',
                    Colors.blue,
                    () {},
                  ),
                  HomeQuickAction(
                    Icons.send_outlined,
                    'Remittance',
                    Colors.teal,
                    () {},
                  ),
                ],
              ),
              HomeMoreTiles(
                tiles: [
                  HomeTile(
                    icon: Icons.work_outline,
                    label: 'Work',
                    summary: 'Owed QAR 170.00',
                    color: Colors.blue,
                    onTap: () => taps++,
                  ),
                  HomeTile(
                    icon: Icons.repeat_outlined,
                    label: 'Recurring',
                    summary: 'Room rent due in 3 days',
                    color: Colors.orange,
                    onTap: () {},
                  ),
                  HomeTile(
                    icon: Icons.backup_outlined,
                    label: 'Backup',
                    summary: 'Save a copy',
                    color: Colors.grey,
                    onTap: () {},
                  ),
                ],
              ),
            ],
          ),
          textScale: 1.6,
          dark: true,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('More'), findsOneWidget);
      await tester.tap(find.text('Expense'));
      await tester.tap(find.text('Work'));
      expect(taps, 2);
    });
  });
}
