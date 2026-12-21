import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/budget.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';
import 'package:my_life_os/features/finance/domain/transaction_type.dart';
import 'package:my_life_os/features/recurring/domain/recurring.dart';
import 'package:my_life_os/features/recurring/domain/recurring_reminder_plan.dart';

/// Salary as it really is for the owner: no fixed job, pay may arrive
/// on the 1st, the 10th or after the 25th, and the amount varies.
const salary = RecurringRule(
  id: 1,
  kind: TransactionType.income,
  title: 'Salary',
  accountId: 1,
  accountName: 'Cash',
  categoryId: 1,
  categoryName: 'Salary',
);

/// Room rent as it really is: fixed amount, due on the 10th.
const rent = RecurringRule(
  id: 2,
  kind: TransactionType.expense,
  title: 'Room rent',
  amountMinor: 80000,
  accountId: 1,
  accountName: 'Cash',
  categoryId: 7,
  categoryName: 'Bills',
  dayOfMonth: 10,
  remindDaysBefore: 3,
);

RecurringItem item(
  RecurringRule rule, {
  String period = '2026-12',
  OccurrenceStatus status = OccurrenceStatus.pending,
  String? snoozedUntil,
}) {
  return RecurringItem(
    rule: rule,
    occurrence: RecurringOccurrence(
      id: rule.id * 10,
      ruleId: rule.id,
      period: period,
      status: status,
      snoozedUntil: snoozedUntil,
    ),
  );
}

void main() {
  group('occurrence generation (current month only, idempotent)', () {
    test('active rules without this month get one; paused do not', () {
      const paused = RecurringRule(
        id: 3,
        kind: TransactionType.expense,
        title: 'Old rent',
        accountId: 1,
        categoryId: 7,
        dayOfMonth: 10,
        isActive: false,
      );
      expect(
        RecurringMath.ruleIdsNeedingCurrentOccurrence(
          rules: [salary, rent, paused],
          ruleIdsWithCurrentOccurrence: const {},
        ),
        [1, 2],
      );
    });

    test('running again creates nothing (no duplicate month)', () {
      // First app open creates December for both rules...
      final first = RecurringMath.ruleIdsNeedingCurrentOccurrence(
        rules: [salary, rent],
        ruleIdsWithCurrentOccurrence: const {},
      );
      // ...every later open sees them existing and creates none,
      // whatever their status (pending, confirmed or skipped).
      final second = RecurringMath.ruleIdsNeedingCurrentOccurrence(
        rules: [salary, rent],
        ruleIdsWithCurrentOccurrence: first.toSet(),
      );
      expect(second, isEmpty);
    });
  });

  group('flexible salary (amount and day vary)', () {
    test('asks about this month without assuming a date or amount', () {
      expect(salary.amountVaries, isTrue);
      expect(salary.isFlexibleDay, isTrue);
      expect(RecurringMath.dueDate(salary, '2026-12'), isNull);
      expect(
        RecurringMath.confirmQuestion(item(salary), '2026-12-21'),
        'Salary expected this month — received?',
      );
      expect(
        RecurringMath.pendingLabel(item(salary), '2026-12-21'),
        'Salary expected this month',
      );
      expect(RecurringMath.isOverdue(item(salary), '2026-12-31'), isFalse);
    });

    test('a past month still pending is overdue, never back-filled', () {
      final november = item(salary, period: '2026-11');
      expect(RecurringMath.isOverdue(november, '2026-12-21'), isTrue);
      expect(
        RecurringMath.confirmQuestion(november, '2026-12-21'),
        'Salary expected in November 2026 — received?',
      );
    });

    test('confirm posts the REAL amount and date he entered', () {
      // Salary arrived late (after the 25th) and lower than hoped:
      // exactly that is posted, nothing assumed.
      final draft = RecurringMath.confirmDraft(
        rule: salary,
        amountMinor: 173050,
        occurredOn: '2026-12-27',
      );
      expect(draft.type, TransactionType.income);
      expect(draft.amountMinor, 173050);
      expect(draft.occurredOn, '2026-12-27');
      expect(draft.note, 'Salary');
    });

    test('confirm refuses zero amount and impossible dates', () {
      expect(
        () => RecurringMath.confirmDraft(
          rule: salary,
          amountMinor: 0,
          occurredOn: '2026-12-27',
        ),
        throwsArgumentError,
      );
      expect(
        () => RecurringMath.confirmDraft(
          rule: salary,
          amountMinor: 100,
          occurredOn: '2026-02-30',
        ),
        throwsArgumentError,
      );
    });
  });

  group('fixed rent (due on the 10th)', () {
    test('due in 3 days / tomorrow / today / overdue', () {
      expect(RecurringMath.dueDate(rent, '2026-12'), '2026-12-10');
      expect(
        RecurringMath.pendingLabel(item(rent), '2026-12-07'),
        'Room rent due in 3 days',
      );
      expect(
        RecurringMath.pendingLabel(item(rent), '2026-12-09'),
        'Room rent due tomorrow',
      );
      expect(
        RecurringMath.pendingLabel(item(rent), '2026-12-10'),
        'Room rent due today',
      );
      expect(RecurringMath.isOverdue(item(rent), '2026-12-10'), isFalse);
      expect(
        RecurringMath.pendingLabel(item(rent), '2026-12-11'),
        'Room rent overdue by 1 day',
      );
      expect(
        RecurringMath.pendingLabel(item(rent), '2026-12-21'),
        'Room rent overdue by 11 days',
      );
      expect(RecurringMath.isOverdue(item(rent), '2026-12-21'), isTrue);
      expect(
        RecurringMath.confirmQuestion(item(rent), '2026-12-07'),
        'Room rent due 10 Dec 2026 — paid?',
      );
    });

    test('day 31 clamps to the last day of a short month', () {
      const endOfMonth = RecurringRule(
        id: 4,
        kind: TransactionType.expense,
        title: 'End of month bill',
        accountId: 1,
        categoryId: 7,
        dayOfMonth: 31,
      );
      expect(RecurringMath.dueDate(endOfMonth, '2026-02'), '2026-02-28');
      expect(RecurringMath.dueDate(endOfMonth, '2028-02'), '2028-02-29');
      expect(RecurringMath.dueDate(endOfMonth, '2026-04'), '2026-04-30');
      expect(RecurringMath.dueDate(endOfMonth, '2026-12'), '2026-12-31');
    });

    test('next expected moves to next month once confirmed/skipped', () {
      expect(
        RecurringMath.nextExpectedLabel(rent, null, '2026-12-07'),
        'Due 10 Dec 2026',
      );
      expect(
        RecurringMath.nextExpectedLabel(
          rent,
          item(rent, status: OccurrenceStatus.confirmed).occurrence,
          '2026-12-11',
        ),
        'Due 10 Jan 2027',
      );
      expect(
        RecurringMath.nextExpectedLabel(
          salary,
          item(salary, status: OccurrenceStatus.skipped).occurrence,
          '2026-12-21',
        ),
        'Next expected in January 2027',
      );
    });
  });

  group('skip / snooze / undo guards', () {
    test('only pending can confirm, skip or snooze', () {
      expect(RecurringMath.canConfirm(OccurrenceStatus.pending), isTrue);
      expect(RecurringMath.canConfirm(OccurrenceStatus.confirmed), isFalse);
      expect(RecurringMath.canConfirm(OccurrenceStatus.skipped), isFalse);
      expect(RecurringMath.canSkip(OccurrenceStatus.pending), isTrue);
      expect(RecurringMath.canSkip(OccurrenceStatus.confirmed), isFalse);
      expect(RecurringMath.canUnskip(OccurrenceStatus.skipped), isTrue);
      expect(RecurringMath.canUnskip(OccurrenceStatus.pending), isFalse);
      expect(
        RecurringMath.canUndoConfirmation(OccurrenceStatus.confirmed),
        isTrue,
      );
      expect(
        RecurringMath.canUndoConfirmation(OccurrenceStatus.pending),
        isFalse,
      );
    });

    test('snoozed pending does not want attention until the date', () {
      final snoozed = item(salary, snoozedUntil: '2026-12-24');
      expect(snoozed.occurrence.needsAttention('2026-12-21'), isFalse);
      expect(snoozed.occurrence.needsAttention('2026-12-24'), isTrue);
      expect(item(salary).occurrence.needsAttention('2026-12-21'), isTrue);
    });

    test('overview splits attention, snoozed and next fixed due', () {
      final overview = RecurringOverview(
        rules: const [salary, rent],
        pending: [
          item(salary, snoozedUntil: '2026-12-24'),
          item(rent),
        ],
        currentByRuleId: const {},
        today: '2026-12-07',
      );
      expect(overview.attention.single.rule.title, 'Room rent');
      expect(overview.snoozed.single.rule.title, 'Salary');
      expect(overview.nextFixedDue?.rule.title, 'Room rent');
    });
  });

  group('food budget month total', () {
    Budget budget(String name, int amount, int spent) => Budget(
      id: name.hashCode,
      categoryId: name.hashCode,
      categoryName: name,
      categoryArchived: false,
      month: BudgetMonth(2026, 12),
      amountMinor: amount,
      spentMinor: spent,
    );

    test('picks the Food budget and shows spent vs budget', () {
      final food = RecurringMath.foodBudget([
        budget('Transport', 20000, 5000),
        budget('Food', 100000, 82000),
      ]);
      expect(food, isNotNull);
      expect(food!.spentMinor, 82000);
      expect(food.remainingMinor, 18000);
      expect(
        RecurringMath.foodBudgetLabel(food),
        'Food: QAR 820.00 of QAR 1,000.00 · QAR 180.00 left',
      );
    });

    test('over-budget food month says by how much', () {
      final food = RecurringMath.foodBudget([budget('food', 50000, 61250)]);
      expect(
        RecurringMath.foodBudgetLabel(food!),
        'Food: QAR 612.50 of QAR 500.00 · over by QAR 112.50',
      );
      expect(RecurringMath.foodBudget([budget('Bills', 1, 1)]), isNull);
      expect(RecurringMath.foodBudget(const []), isNull);
    });
  });

  group('reminder planner (fixed day only)', () {
    RecurringOverview overviewOf(List<RecurringItem> pending) {
      return RecurringOverview(
        rules: const [salary, rent],
        pending: pending,
        currentByRuleId: const {},
        today: '2026-12-01',
      );
    }

    test('rent reminds 3 days before the 10th at 9 AM, no amount', () {
      final requests = RecurringReminderPlanner.plan(
        overview: overviewOf([item(rent)]),
        now: DateTime(2026, 12, 1, 8),
      );
      // December's reminder, plus January's planned ahead so it
      // arrives even if the app is not opened in January first.
      expect(requests, hasLength(2));
      expect(requests.last.date, '2027-01-07');
      expect(requests.first.id, RecurringReminderPlanner.baseId);
      expect(requests.first.date, '2026-12-07');
      expect(requests.first.hour, 9);
      expect(requests.first.body, contains('Room rent is due 10 Dec 2026'));
      expect(requests.first.body, isNot(contains('800')));
      expect(requests.first.channelId, 'recurring_reminders');
    });

    test('flexible salary never gets a phone reminder', () {
      expect(
        RecurringReminderPlanner.plan(
          overview: overviewOf([item(salary)]),
          now: DateTime(2026, 12, 1, 8),
        ).where((r) => r.body.contains('Salary')),
        isEmpty,
      );
    });

    test('past reminders and snoozes are honoured', () {
      // December's reminder moment (7 Dec 9 AM) already passed: only
      // January's planned-ahead reminder remains.
      final late = RecurringReminderPlanner.plan(
        overview: overviewOf([item(rent)]),
        now: DateTime(2026, 12, 8, 8),
      );
      expect(late.map((r) => r.date), ['2027-01-07']);
      // Snoozed to the 9th: the reminder moves with it.
      final snoozed = RecurringReminderPlanner.plan(
        overview: overviewOf([item(rent, snoozedUntil: '2026-12-09')]),
        now: DateTime(2026, 12, 1, 8),
      );
      expect(snoozed.first.date, '2026-12-09');
    });

    test('ids stay in their own range (savings/tasks untouched)', () {
      expect(RecurringReminderPlanner.allIds.first, 930000);
      expect(RecurringReminderPlanner.allIds.last, 930049);
    });
  });
}
