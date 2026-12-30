import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/work/domain/salary_slip.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';
import 'package:my_life_os/features/work/domain/work_job.dart';

// Salary slip rules: net = gross expected − deductions, both
// differences (vs gross, vs net) are exact, overdue derives from
// the period month, yearly totals compare received against the
// net expected of received slips only, the receive choice always
// pre-selects the option that cannot double-count income, and the
// expected-amount suggestion comes from the monthly rate, the
// month's promised work total, or the previous slip — never
// invented.

SalarySlip slip({
  int id = 1,
  String period = '2026-11',
  int? jobId = 1,
  String employerName = 'ABC Company',
  int expectedMinor = 250000,
  int? actualReceivedMinor,
  String? receivedOn,
  int? transactionId,
  List<SalaryDeduction> deductions = const [],
}) {
  final received = actualReceivedMinor != null;
  return SalarySlip(
    id: id,
    period: period,
    jobId: jobId,
    employerName: employerName,
    expectedMinor: expectedMinor,
    actualReceivedMinor: actualReceivedMinor,
    receivedOn: received ? (receivedOn ?? '2026-12-05') : null,
    transactionId: transactionId,
    status: received ? SalarySlipStatus.received : SalarySlipStatus.expected,
    deductions: deductions,
  );
}

SalaryIncomeCandidate candidate({
  required int id,
  required int amountMinor,
  String occurredOn = '2026-12-05',
  String? categoryName,
}) {
  return SalaryIncomeCandidate(
    transactionId: id,
    amountMinor: amountMinor,
    occurredOn: occurredOn,
    accountId: 1,
    accountName: 'Cash',
    categoryName: categoryName,
  );
}

void main() {
  group('deduction and difference math', () {
    test('net expected is gross minus itemised deductions', () {
      final s = slip(
        deductions: const [
          SalaryDeduction(name: 'Food', amountMinor: 30000),
          SalaryDeduction(name: 'Accommodation', amountMinor: 20000),
        ],
      );
      expect(s.deductionsTotalMinor, 50000);
      expect(s.netExpectedMinor, 200000);
    });

    test('no deductions means net equals gross', () {
      expect(slip().netExpectedMinor, 250000);
      expect(slip().deductionsTotalMinor, 0);
    });

    test('differences vs net and vs gross are separate and exact', () {
      final s = slip(
        actualReceivedMinor: 195000,
        deductions: const [SalaryDeduction(name: 'Food', amountMinor: 50000)],
      );
      // Short by 50.00 against what should have arrived after
      // deductions, short by 550.00 against the gross.
      expect(s.differenceVsNetMinor, -5000);
      expect(s.differenceVsExpectedMinor, -55000);
    });

    test('extra money shows as a positive difference', () {
      final s = slip(actualReceivedMinor: 260000);
      expect(s.differenceVsNetMinor, 10000);
      expect(s.differenceVsExpectedMinor, 10000);
    });

    test('differences are null until received', () {
      expect(slip().differenceVsNetMinor, isNull);
      expect(slip().differenceVsExpectedMinor, isNull);
    });
  });

  group('status derivation', () {
    const today = '2026-12-28';

    test('received slip is received whatever the period', () {
      expect(
        slip(actualReceivedMinor: 1).stateOn(today),
        SalarySlipState.received,
      );
    });

    test('expected slip for a past month is overdue', () {
      expect(slip(period: '2026-11').stateOn(today), SalarySlipState.overdue);
      expect(slip(period: '2025-12').stateOn(today), SalarySlipState.overdue);
    });

    test('expected slip for this or a future month is waiting', () {
      expect(slip(period: '2026-12').stateOn(today), SalarySlipState.waiting);
      expect(slip(period: '2027-01').stateOn(today), SalarySlipState.waiting);
    });
  });

  group('yearly totals', () {
    test('difference uses received slips only', () {
      final totals = SalaryYearTotals.from([
        slip(
          id: 1,
          period: '2026-10',
          actualReceivedMinor: 200000,
          deductions: const [SalaryDeduction(name: 'Food', amountMinor: 50000)],
        ),
        slip(
          id: 2,
          period: '2026-11',
          actualReceivedMinor: 190000,
          deductions: const [SalaryDeduction(name: 'Food', amountMinor: 50000)],
        ),
        // Still waiting: counts in gross expected, never makes the
        // year look short, its planned deductions do not count.
        slip(
          id: 3,
          period: '2026-12',
          deductions: const [SalaryDeduction(name: 'Food', amountMinor: 50000)],
        ),
        // Another year is ignored.
        slip(id: 4, period: '2025-12', actualReceivedMinor: 99900),
      ], 2026);
      expect(totals.slipCount, 3);
      expect(totals.receivedCount, 2);
      expect(totals.expectedMinor, 750000);
      expect(totals.receivedMinor, 390000);
      expect(totals.deductionsMinor, 100000);
      expect(totals.netExpectedOfReceivedMinor, 400000);
      expect(totals.differenceMinor, -10000);
    });

    test('months always has 12 entries with per-month sums', () {
      final totals = SalaryYearTotals.from([
        slip(id: 1, period: '2026-01', actualReceivedMinor: 250000),
        slip(
          id: 2,
          period: '2026-01',
          jobId: 2,
          expectedMinor: 100000,
          actualReceivedMinor: 90000,
        ),
      ], 2026);
      expect(totals.months.length, 12);
      expect(totals.months[0].expectedMinor, 350000);
      expect(totals.months[0].receivedMinor, 340000);
      expect(totals.months[0].hasSlip, isTrue);
      expect(totals.months[1].hasSlip, isFalse);
      expect(totals.months[1].expectedMinor, 0);
    });

    test('empty year totals are zero', () {
      final totals = SalaryYearTotals.from(const [], 2026);
      expect(totals.slipCount, 0);
      expect(totals.differenceMinor, 0);
      expect(totals.months.length, 12);
    });
  });

  group('no-double-income choice', () {
    test('exact unlinked income pre-selects linking it', () {
      final choice = SalaryLinkChoice.recommend(
        candidates: [candidate(id: 1, amountMinor: 200000)],
        targetMinor: 200000,
        alreadyRecorded: const SalaryAlreadyRecorded(
          workReceiptCount: 20,
          workReceiptTotalMinor: 200000,
          workReceiptPostedMinor: 200000,
        ),
      );
      expect(choice, SalaryIncomeChoice.linkExisting);
    });

    test(
      'work receipts already recording the salary steer to no new income',
      () {
        final choice = SalaryLinkChoice.recommend(
          candidates: [candidate(id: 1, amountMinor: 50000)],
          targetMinor: 200000,
          alreadyRecorded: const SalaryAlreadyRecorded(
            workReceiptCount: 20,
            workReceiptTotalMinor: 200000,
            workReceiptPostedMinor: 200000,
          ),
        );
        expect(choice, SalaryIncomeChoice.alreadyRecorded);
      },
    );

    test('confirmed recurring salary steers to no new income', () {
      final choice = SalaryLinkChoice.recommend(
        candidates: const [],
        targetMinor: 200000,
        alreadyRecorded: const SalaryAlreadyRecorded(
          recurringCount: 1,
          recurringTotalMinor: 200000,
          recurringTitles: ['Salary'],
        ),
      );
      expect(choice, SalaryIncomeChoice.alreadyRecorded);
    });

    test('nothing recorded anywhere pre-selects creating the income', () {
      final choice = SalaryLinkChoice.recommend(
        candidates: [candidate(id: 1, amountMinor: 50000)],
        targetMinor: 200000,
        alreadyRecorded: const SalaryAlreadyRecorded(),
      );
      expect(choice, SalaryIncomeChoice.createNew);
    });

    test('candidates rank exact, then salary category, then closest', () {
      final ranked = SalaryLinkChoice.ranked([
        candidate(id: 1, amountMinor: 190000, categoryName: 'Gift'),
        candidate(id: 2, amountMinor: 200000, categoryName: 'Gift'),
        candidate(id: 3, amountMinor: 195000, categoryName: 'Salary'),
        candidate(id: 4, amountMinor: 199000, categoryName: 'Gift'),
      ], 200000);
      expect(ranked.map((c) => c.transactionId).toList(), [2, 3, 4, 1]);
    });
  });

  group('expected amount suggestion', () {
    WorkJob job({
      WorkPayType payType = WorkPayType.hourly,
      int? rateMinor = 1000,
    }) {
      return WorkJob(
        id: 1,
        company: 'ABC Company',
        payType: payType,
        rateMinor: rateMinor,
        startDate: '2026-01-01',
      );
    }

    WorkEntry duty(String date, {int overtimeMinutes = 0, int? promised}) {
      return WorkEntry(
        id: date.hashCode,
        kind: WorkKind.duty,
        workDate: date,
        basicMinutes: 600,
        overtimeMinutes: overtimeMinutes,
        promisedMinor: promised,
        receivedMinor: 0,
        jobId: 1,
      );
    }

    test('monthly-fixed job suggests its rate', () {
      final suggestion = suggestExpected(
        job: job(payType: WorkPayType.monthly, rateMinor: 250000),
        entries: [duty('2026-11-02'), duty('2026-11-03')],
        period: '2026-11',
      );
      expect(suggestion?.amountMinor, 250000);
      expect(suggestion?.source, SalaryExpectedSource.monthlyRate);
      expect(suggestion?.dutyDays, 2);
    });

    test('hourly job suggests the promised duty total for the month', () {
      // 10 basic hours at QAR 10/h = 100.00 a day.
      final suggestion = suggestExpected(
        job: job(),
        entries: [
          duty('2026-11-02'),
          duty('2026-11-03', overtimeMinutes: 120),
          duty('2026-10-31'), // other month: ignored
        ],
        period: '2026-11',
      );
      expect(suggestion?.amountMinor, 10000 + 12000);
      expect(suggestion?.source, SalaryExpectedSource.workPromised);
      expect(suggestion?.dutyDays, 2);
      expect(suggestion?.overtimeMinutes, 120);
    });

    test('falls back to the previous slip, then to nothing', () {
      final fromPrevious = suggestExpected(
        job: job(rateMinor: null),
        entries: const [],
        period: '2026-11',
        previousExpectedMinor: 240000,
      );
      expect(fromPrevious?.amountMinor, 240000);
      expect(fromPrevious?.source, SalaryExpectedSource.previousSlip);

      expect(
        suggestExpected(job: null, entries: const [], period: '2026-11'),
        isNull,
      );
    });
  });

  group('period helpers', () {
    test('valid periods only', () {
      expect(SalaryPeriod.isValid('2026-11'), isTrue);
      expect(SalaryPeriod.isValid('2026-13'), isFalse);
      expect(SalaryPeriod.isValid('2026-1'), isFalse);
      expect(SalaryPeriod.isValid('1999-12'), isFalse);
    });

    test('shift crosses years', () {
      expect(SalaryPeriod.shift('2026-12', 1), '2027-01');
      expect(SalaryPeriod.shift('2026-01', -1), '2025-12');
    });

    test('candidate window ends after the following month', () {
      expect(SalaryPeriod.firstDay('2026-11'), '2026-11-01');
      expect(SalaryPeriod.windowEnd('2026-11'), '2026-12-31');
      expect(SalaryPeriod.windowEnd('2026-12'), '2027-01-31');
      // Leap February.
      expect(SalaryPeriod.windowEnd('2028-01'), '2028-02-29');
    });
  });
}
