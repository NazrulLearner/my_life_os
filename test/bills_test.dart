import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/data/bill_reminder_service.dart';
import 'package:my_life_os/features/finance/domain/bill.dart';
import 'package:my_life_os/features/finance/domain/bill_reminder_plan.dart';
import 'package:my_life_os/shared/services/reminder_scheduler.dart';

// Bill calendar rules: due dates derive from the anchor and
// frequency (monthly clamps at month end, yearly Feb 29 clamps,
// weekly every 7 days, nothing before the anchor), period keys
// match the backup cross-check, paid/overdue/upcoming derive
// from payments, totals stay per currency (QAR and BDT never
// added), a period can be paid only once, and reminders watch
// the earliest unpaid period of each active bill.

const today = '2026-12-28';

Bill bill({
  int id = 1,
  String name = 'Room rent',
  int? amountMinor = 120000,
  bool isVariable = false,
  String currencyCode = 'QAR',
  BillFrequency frequency = BillFrequency.monthly,
  String anchorDate = '2026-01-31',
  int remindDaysBefore = 3,
  bool isActive = true,
  int paymentCount = 0,
}) {
  return Bill(
    id: id,
    name: name,
    amountMinor: amountMinor,
    isVariable: isVariable,
    accountId: 1,
    accountName: 'Cash',
    currencyCode: currencyCode,
    categoryId: 2,
    categoryName: 'Bills',
    frequency: frequency,
    anchorDate: anchorDate,
    remindDaysBefore: remindDaysBefore,
    isActive: isActive,
    paymentCount: paymentCount,
  );
}

BillPayment payment({
  int id = 1,
  int billId = 1,
  required String periodKey,
  required String dueOn,
  int amountMinor = 120000,
  String paidOn = '2026-01-30',
}) {
  return BillPayment(
    id: id,
    billId: billId,
    periodKey: periodKey,
    dueOn: dueOn,
    amountMinor: amountMinor,
    accountId: 1,
    accountName: 'Cash',
    transactionId: 100 + id,
    paidOn: paidOn,
  );
}

class FakeScheduler implements ReminderScheduler {
  ReminderPermission current = ReminderPermission.granted;
  final Map<int, ReminderRequest> scheduled = {};

  @override
  Future<void> initialize() async {}
  @override
  Future<ReminderPermission> permission() async => current;
  @override
  Future<ReminderPermission> requestPermission() async => current;

  @override
  Future<void> cancel(Iterable<int> ids) async {
    for (final id in ids) {
      scheduled.remove(id);
    }
  }

  @override
  Future<void> schedule(List<ReminderRequest> requests) async {
    for (final request in requests) {
      scheduled[request.id] = request; // same id replaces
    }
  }
}

void main() {
  group('due-date derivation', () {
    test('monthly anchor 31st clamps Feb, back to 31st in Mar', () {
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.monthly,
          anchorDate: '2026-01-31',
          start: '2026-01-01',
          end: '2026-05-31',
        ),
        ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31'],
      );
      // Leap year February keeps the 29th.
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.monthly,
          anchorDate: '2028-01-31',
          start: '2028-02-01',
          end: '2028-02-29',
        ),
        ['2028-02-29'],
      );
    });

    test('yearly Feb 29 clamps to Feb 28 in non-leap years', () {
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.yearly,
          anchorDate: '2028-02-29',
          start: '2028-01-01',
          end: '2032-12-31',
        ),
        ['2028-02-29', '2029-02-28', '2030-02-28', '2031-02-28', '2032-02-29'],
      );
    });

    test('weekly is every 7 days from the anchor, across months', () {
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.weekly,
          anchorDate: '2026-12-25',
          start: '2026-12-01',
          end: '2027-01-31',
        ),
        [
          '2026-12-25',
          '2027-01-01',
          '2027-01-08',
          '2027-01-15',
          '2027-01-22',
          '2027-01-29',
        ],
      );
      // A range starting mid-rhythm lands on the rhythm, not on
      // the range start.
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.weekly,
          anchorDate: '2026-12-25',
          start: '2026-12-27',
          end: '2027-01-10',
        ),
        ['2027-01-01', '2027-01-08'],
      );
    });

    test('occurrences before the anchor do not exist', () {
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.monthly,
          anchorDate: '2026-06-15',
          start: '2026-01-01',
          end: '2026-08-31',
        ),
        ['2026-06-15', '2026-07-15', '2026-08-15'],
      );
      expect(
        billDueDatesBetween(
          frequency: BillFrequency.yearly,
          anchorDate: '2026-06-15',
          start: '2020-01-01',
          end: '2026-06-14',
        ),
        isEmpty,
      );
    });

    test('isBillDueDate accepts only real due dates', () {
      bool check(String dueOn) => isBillDueDate(
        frequency: BillFrequency.monthly,
        anchorDate: '2026-01-31',
        dueOn: dueOn,
      );
      expect(check('2026-02-28'), isTrue); // clamped February
      expect(check('2026-02-27'), isFalse);
      expect(check('2026-03-30'), isFalse); // back to the 31st
      expect(check('2026-03-31'), isTrue);
      expect(check('2025-12-31'), isFalse); // before anchor
      expect(check('not-a-date'), isFalse);
      expect(
        isBillDueDate(
          frequency: BillFrequency.weekly,
          anchorDate: '2026-12-25',
          dueOn: '2027-01-02',
        ),
        isFalse,
      );
    });
  });

  group('period keys', () {
    test('monthly YYYY-MM, yearly YYYY, weekly the due date', () {
      expect(billPeriodKey(BillFrequency.monthly, '2026-02-28'), '2026-02');
      expect(billPeriodKey(BillFrequency.yearly, '2029-02-28'), '2029');
      expect(billPeriodKey(BillFrequency.weekly, '2027-01-01'), '2027-01-01');
    });

    test('clamped February and March are different periods', () {
      final feb = billPeriodKey(BillFrequency.monthly, '2026-02-28');
      final mar = billPeriodKey(BillFrequency.monthly, '2026-03-31');
      expect(feb, isNot(mar));
    });
  });

  group('occurrence states', () {
    test('paid, overdue, due today and upcoming derive', () {
      final rent = bill(anchorDate: '2026-12-01');
      final paid = BillOccurrence(
        bill: rent,
        dueOn: '2026-12-01',
        periodKey: '2026-12',
        payment: payment(periodKey: '2026-12', dueOn: '2026-12-01'),
      );
      expect(paid.stateOn(today), BillOccurrenceState.paid);
      expect(paid.isOverdueOn(today), isFalse);

      final overdue = BillOccurrence(
        bill: rent,
        dueOn: '2026-12-25',
        periodKey: '2026-12',
      );
      expect(overdue.stateOn(today), BillOccurrenceState.overdue);
      expect(overdue.isOverdueOn(today), isTrue);
      expect(overdue.overdueDaysOn(today), 3);

      final dueToday = BillOccurrence(
        bill: rent,
        dueOn: today,
        periodKey: '2026-12',
      );
      expect(dueToday.stateOn(today), BillOccurrenceState.dueToday);

      final upcoming = BillOccurrence(
        bill: rent,
        dueOn: '2027-01-05',
        periodKey: '2027-01',
      );
      expect(upcoming.stateOn(today), BillOccurrenceState.upcoming);
    });

    test('an inactive bill is never overdue', () {
      final inactive = BillOccurrence(
        bill: bill(isActive: false),
        dueOn: '2026-12-01',
        periodKey: '2026-12',
      );
      expect(inactive.isOverdueOn(today), isFalse);
      expect(inactive.overdueDaysOn(today), 0);
    });

    test('month view hides inactive unpaid, keeps inactive paid', () {
      final overview = BillOverview(
        bills: [
          bill(id: 1, name: 'Rent', anchorDate: '2026-12-05'),
          bill(
            id: 2,
            name: 'Old internet',
            anchorDate: '2026-12-10',
            isActive: false,
          ),
          bill(
            id: 3,
            name: 'Old gym',
            anchorDate: '2026-12-12',
            isActive: false,
          ),
        ],
        payments: [
          payment(
            billId: 3,
            periodKey: '2026-12',
            dueOn: '2026-12-12',
            paidOn: '2026-12-11',
          ),
        ],
      );
      final occurrences = billOccurrencesInMonth(
        overview,
        year: 2026,
        month: 12,
      );
      expect(occurrences.map((o) => o.bill.id), [1, 3]);
      expect(occurrences.last.isPaid, isTrue);
    });

    test('weekly bill appears several times in one month', () {
      final overview = BillOverview(
        bills: [
          bill(
            name: 'Weekly bazaar',
            frequency: BillFrequency.weekly,
            anchorDate: '2026-12-04',
          ),
        ],
        payments: const [],
      );
      final occurrences = billOccurrencesInMonth(
        overview,
        year: 2026,
        month: 12,
      );
      expect(occurrences.map((o) => o.dueOn), [
        '2026-12-04',
        '2026-12-11',
        '2026-12-18',
        '2026-12-25',
      ]);
      expect(occurrences.map((o) => o.periodKey), [
        '2026-12-04',
        '2026-12-11',
        '2026-12-18',
        '2026-12-25',
      ]);
    });
  });

  group('earliest unpaid and double-pay guard', () {
    test('earliest unpaid skips paid periods, keeps overdue first', () {
      final rent = bill(anchorDate: '2026-10-31');
      final payments = [
        payment(periodKey: '2026-10', dueOn: '2026-10-31'),
        payment(id: 2, periodKey: '2026-11', dueOn: '2026-11-30'),
      ];
      final next = earliestUnpaidOccurrence(rent, payments, today);
      expect(next?.dueOn, '2026-12-31');
      expect(next?.periodKey, '2026-12');
    });

    test('paying ahead moves earliest unpaid past today', () {
      final rent = bill(anchorDate: '2026-12-31');
      final payments = [
        payment(periodKey: '2026-12', dueOn: '2026-12-31'),
        payment(id: 2, periodKey: '2027-01', dueOn: '2027-01-31'),
      ];
      expect(
        earliestUnpaidOccurrence(rent, payments, today)?.dueOn,
        '2027-02-28',
      );
    });

    test('inactive bill has no earliest unpaid', () {
      expect(
        earliestUnpaidOccurrence(bill(isActive: false), const [], today),
        isNull,
      );
    });

    test('isBillPeriodPaid is the double-pay check', () {
      final payments = [payment(periodKey: '2026-12', dueOn: '2026-12-31')];
      expect(
        isBillPeriodPaid(payments, billId: 1, periodKey: '2026-12'),
        isTrue,
      );
      expect(
        isBillPeriodPaid(payments, billId: 1, periodKey: '2027-01'),
        isFalse,
      );
      expect(
        isBillPeriodPaid(payments, billId: 2, periodKey: '2026-12'),
        isFalse,
      );
    });
  });

  group('month totals per currency', () {
    test('QAR and BDT are never summed; paid counts at actual', () {
      final overview = BillOverview(
        bills: [
          bill(id: 1, name: 'Rent', anchorDate: '2026-12-01'),
          bill(
            id: 2,
            name: 'Electricity',
            amountMinor: 20000,
            isVariable: true,
            anchorDate: '2026-12-15',
          ),
          bill(
            id: 3,
            name: 'Barir bazar',
            amountMinor: 500000,
            currencyCode: 'BDT',
            anchorDate: '2026-12-20',
          ),
          bill(
            id: 4,
            name: 'Water',
            amountMinor: null,
            isVariable: true,
            anchorDate: '2026-12-22',
          ),
        ],
        payments: [
          // Electricity estimate was 200.00, actual 235.50.
          payment(
            billId: 2,
            periodKey: '2026-12',
            dueOn: '2026-12-15',
            amountMinor: 23550,
            paidOn: '2026-12-16',
          ),
        ],
      );
      final totals = BillMonthTotals.from(
        billOccurrencesInMonth(overview, year: 2026, month: 12),
      );
      expect(totals.expectedByCurrency, {'QAR': 120000 + 23550, 'BDT': 500000});
      expect(totals.paidByCurrency, {'QAR': 23550});
      expect(totals.unknownAmountCount, 1); // water, no estimate
      expect(totals.paidCount, 1);
      expect(totals.totalCount, 4);
    });
  });

  group('summary', () {
    test('overdue counts every missed period; due soon is 7 days', () {
      final overview = BillOverview(
        bills: [
          // Due Oct 31, Nov 30, Dec 31: two overdue, one soon
          // (Dec 31 is within 7 days of Dec 28).
          bill(id: 1, name: 'Rent', anchorDate: '2026-10-31'),
          // Due Jan 20: neither overdue nor soon.
          bill(
            id: 2,
            name: 'Internet',
            amountMinor: 10000,
            anchorDate: '2026-12-20',
          ),
          // Inactive: never counts.
          bill(id: 3, name: 'Old', anchorDate: '2026-01-01', isActive: false),
          // BDT overdue, kept apart from QAR.
          bill(
            id: 4,
            name: 'Barir bill',
            amountMinor: 300000,
            currencyCode: 'BDT',
            anchorDate: '2026-12-01',
          ),
        ],
        payments: [
          payment(
            billId: 2,
            periodKey: '2026-12',
            dueOn: '2026-12-20',
            amountMinor: 10000,
            paidOn: '2026-12-19',
          ),
        ],
      );
      final summary = BillSummary.from(overview, today);
      expect(summary.overdueCount, 3); // rent x2 + barir x1
      expect(summary.overdueByCurrency, {'QAR': 240000, 'BDT': 300000});
      // Rent Dec 31 and the barir bill's next period Jan 1 are
      // both within 7 days of Dec 28.
      expect(summary.dueSoonCount, 2);
      expect(summary.dueSoonByCurrency, {'QAR': 120000, 'BDT': 300000});
      expect(summary.attentionCount, 5);
    });

    test('variable bill without estimate counts, amount unknown', () {
      final overview = BillOverview(
        bills: [
          bill(
            name: 'Electricity',
            amountMinor: null,
            isVariable: true,
            anchorDate: '2026-12-01',
          ),
        ],
        payments: const [],
      );
      final summary = BillSummary.from(overview, today);
      expect(summary.overdueCount, 1);
      expect(summary.overdueByCurrency, isEmpty);
      expect(summary.overdueUnknownCount, 1);
    });
  });

  group('input validation', () {
    BillInput check({
      String name = 'Rent',
      int? amountMinor = 120000,
      bool isVariable = false,
      int accountId = 1,
      int categoryId = 2,
      String anchorDate = '2026-01-31',
      int remindDaysBefore = 3,
    }) {
      return BillInput.check(
        name: name,
        amountMinor: amountMinor,
        isVariable: isVariable,
        accountId: accountId,
        categoryId: categoryId,
        frequency: BillFrequency.monthly,
        anchorDate: anchorDate,
        remindDaysBefore: remindDaysBefore,
        isActive: true,
      );
    }

    test('fixed bill must name its amount; variable may omit it', () {
      expect(() => check(amountMinor: null), throwsArgumentError);
      expect(check(amountMinor: null, isVariable: true).amountMinor, isNull);
      expect(check(amountMinor: 5000, isVariable: true).amountMinor, 5000);
      expect(() => check(amountMinor: 0), throwsArgumentError);
      expect(
        () => check(amountMinor: -1, isVariable: true),
        throwsArgumentError,
      );
    });

    test('name, account, category, date and remind range checked', () {
      expect(() => check(name: '  '), throwsArgumentError);
      expect(check(name: '  Rent  ').name, 'Rent');
      expect(() => check(accountId: 0), throwsArgumentError);
      expect(() => check(categoryId: 0), throwsArgumentError);
      expect(() => check(anchorDate: '2026-02-30'), throwsArgumentError);
      expect(() => check(remindDaysBefore: 31), throwsArgumentError);
      expect(() => check(remindDaysBefore: -1), throwsArgumentError);
      expect(check(remindDaysBefore: 0).remindDaysBefore, 0);
      expect(check(remindDaysBefore: 30).remindDaysBefore, 30);
    });

    test('payment checks: amount, account, real non-future date', () {
      String? pay({
        int amountMinor = 120000,
        int accountId = 1,
        String paidOn = today,
      }) {
        return BillInput.checkPayment(
          amountMinor: amountMinor,
          accountId: accountId,
          paidOn: paidOn,
          today: today,
          note: '  paid at office  ',
        );
      }

      expect(pay(), 'paid at office');
      expect(() => pay(amountMinor: 0), throwsArgumentError);
      expect(() => pay(accountId: 0), throwsArgumentError);
      expect(() => pay(paidOn: '2026-12-29'), throwsArgumentError);
      expect(() => pay(paidOn: '2026-13-01'), throwsArgumentError);
    });
  });

  group('reminder plan', () {
    test('schedules at 9 AM, remind-days before the due date', () {
      final overview = BillOverview(
        bills: [bill(anchorDate: '2027-01-10', remindDaysBefore: 3)],
        payments: const [],
      );
      final plan = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 10),
      );
      expect(plan, hasLength(1));
      expect(plan.single.date, '2027-01-07');
      expect(plan.single.hour, 9);
      expect(plan.single.id, BillReminderPlanner.baseId);
      expect(plan.single.channelId, 'bill_reminders');
      expect(plan.single.body, contains('Room rent'));
      expect(plan.single.body, contains('QAR 1,200.00'));
    });

    test('paid period moves reminder to the next period', () {
      final overview = BillOverview(
        bills: [bill(anchorDate: '2026-12-31', remindDaysBefore: 3)],
        payments: [
          payment(periodKey: '2026-12', dueOn: '2026-12-31', paidOn: today),
        ],
      );
      final plan = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 10),
      );
      // Next due Jan 31, remind Jan 28.
      expect(plan.single.date, '2027-01-28');
    });

    test('overdue bill reminds at the next 9 AM, saying was due', () {
      final overview = BillOverview(
        bills: [bill(anchorDate: '2026-12-01', remindDaysBefore: 3)],
        payments: const [],
      );
      final morning = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 8),
      );
      expect(morning.single.date, '2026-12-28');
      expect(morning.single.body, contains('was due'));
      final evening = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 20),
      );
      expect(evening.single.date, '2026-12-29');
    });

    test('inactive bills get no reminder; variable shows no amount', () {
      final overview = BillOverview(
        bills: [
          bill(id: 1, name: 'Old', anchorDate: '2027-01-05', isActive: false),
          bill(
            id: 2,
            name: 'Electricity',
            amountMinor: null,
            isVariable: true,
            anchorDate: '2027-01-05',
            remindDaysBefore: 0,
          ),
        ],
        payments: const [],
      );
      final plan = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 10),
      );
      expect(plan, hasLength(1));
      expect(plan.single.body, contains('Electricity'));
      expect(plan.single.body, isNot(contains('QAR')));
      expect(plan.single.date, '2027-01-05');
    });

    test('soonest first, ids stay inside the bill range', () {
      final overview = BillOverview(
        bills: [
          bill(id: 1, name: 'Later', anchorDate: '2027-02-01'),
          bill(id: 2, name: 'Sooner', anchorDate: '2027-01-02'),
        ],
        payments: const [],
      );
      final plan = BillReminderPlanner.plan(
        overview: overview,
        now: DateTime(2026, 12, 28, 10),
      );
      expect(plan.map((r) => r.body.contains('Sooner')), [true, false]);
      for (final request in plan) {
        expect(
          request.id,
          inInclusiveRange(
            BillReminderPlanner.baseId,
            BillReminderPlanner.baseId + BillReminderPlanner.maxScheduled - 1,
          ),
        );
      }
    });
  });

  group('reminder service', () {
    test('sync replaces stale reminders; denied cancels all', () async {
      final scheduler = FakeScheduler();
      var overview = BillOverview(
        bills: [bill(anchorDate: '2027-01-10')],
        payments: const [],
      );
      final service = BillReminderService(
        loadOverview: () async => overview,
        scheduler: scheduler,
        now: () => DateTime(2026, 12, 28, 10),
      );
      await service.sync();
      expect(scheduler.scheduled, hasLength(1));

      // Bill deactivated: the stale reminder must go.
      overview = BillOverview(
        bills: [bill(anchorDate: '2027-01-10', isActive: false)],
        payments: const [],
      );
      await service.sync();
      expect(scheduler.scheduled, isEmpty);

      // Permission denied: nothing scheduled.
      overview = BillOverview(
        bills: [bill(anchorDate: '2027-01-10')],
        payments: const [],
      );
      scheduler.current = ReminderPermission.denied;
      await service.sync();
      expect(scheduler.scheduled, isEmpty);
    });
  });
}
