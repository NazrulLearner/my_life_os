import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/work/domain/work_entry.dart';

WorkEntry duty(
  String date, {
  int id = 1,
  int basic = 600,
  int overtime = 0,
  int? promised,
  int received = 0,
}) => WorkEntry(
  id: id,
  kind: WorkKind.duty,
  workDate: date,
  basicMinutes: basic,
  overtimeMinutes: overtime,
  promisedMinor: promised,
  receivedMinor: received,
);

WorkEntry extra(
  String date, {
  int id = 2,
  String person = 'Contractor',
  String title = 'Plumbing',
  int? promised,
  int received = 0,
}) => WorkEntry(
  id: id,
  kind: WorkKind.extra,
  workDate: date,
  basicMinutes: 420,
  overtimeMinutes: 0,
  title: title,
  personName: person,
  promisedMinor: promised,
  receivedMinor: received,
);

void main() {
  group('WorkMath.formatMinutes', () {
    test('formats whole, half and partial hours', () {
      expect(WorkMath.formatMinutes(0), '0 h');
      expect(WorkMath.formatMinutes(600), '10 h');
      expect(WorkMath.formatMinutes(90), '1.5 h');
      expect(WorkMath.formatMinutes(45), '45 min');
      expect(WorkMath.formatMinutes(75), '1 h 15 min');
    });
  });

  group('Friday handling', () {
    test('2026-12-18 is a Friday, 2026-12-19 is not', () {
      // 18 Dec 2026 is a Friday; 19 Dec 2026 is a Saturday.
      expect(WorkMath.isFriday('2026-12-18'), isTrue);
      expect(WorkMath.isFriday('2026-12-19'), isFalse);
      expect(duty('2026-12-18').isFriday, isTrue);
    });

    test('extra work on Friday still counts in the month summary', () {
      final summary = WorkMonthSummary.from([
        extra('2026-12-18', promised: 10000, received: 4000),
      ], '2026-12');
      expect(summary.extraJobs, 1);
      expect(summary.dutyDays, 0);
      expect(summary.owedMinor, 6000);
    });
  });

  group('WorkMath.canReceive (receipt invariants)', () {
    test('partial receipts up to the promised amount are allowed', () {
      expect(
        WorkMath.canReceive(
          promisedMinor: 77000,
          alreadyReceivedMinor: 60000,
          amountMinor: 17000,
        ),
        isTrue,
      );
      expect(
        WorkMath.canReceive(
          promisedMinor: 77000,
          alreadyReceivedMinor: 60000,
          amountMinor: 17001,
        ),
        isFalse,
      );
    });

    test('unknown promised amount accepts any positive payment', () {
      expect(
        WorkMath.canReceive(
          promisedMinor: null,
          alreadyReceivedMinor: 50000,
          amountMinor: 999999,
        ),
        isTrue,
      );
    });

    test('zero and negative payments are refused', () {
      expect(
        WorkMath.canReceive(
          promisedMinor: null,
          alreadyReceivedMinor: 0,
          amountMinor: 0,
        ),
        isFalse,
      );
      expect(
        WorkMath.canReceive(
          promisedMinor: 100,
          alreadyReceivedMinor: 0,
          amountMinor: -5,
        ),
        isFalse,
      );
    });
  });

  group('WorkEntry owed', () {
    test('promised minus received; unknown promised means unknown owed', () {
      expect(
        extra('2026-12-19', promised: 77000, received: 60000).owedMinor,
        17000,
      );
      expect(extra('2026-12-19', received: 60000).owedMinor, isNull);
      expect(
        extra('2026-12-19', promised: 60000, received: 60000).isFullyPaid,
        isTrue,
      );
    });
  });

  group('WorkMonthSummary', () {
    final entries = [
      duty('2026-12-17', id: 1, overtime: 60),
      duty('2026-12-19', id: 2, overtime: 30),
      duty('2026-12-20', id: 3),
      // Extra job partly paid: promised 770, received 600, owed 170.
      extra('2026-12-19', id: 4, promised: 77000, received: 60000),
      // Extra job, promised not known: received counts, owed does not.
      extra(
        '2026-12-20',
        id: 5,
        person: 'Neighbour',
        title: 'Sewing',
        received: 5500,
      ),
      // Another month: excluded from December.
      extra('2026-11-30', id: 6, promised: 10000, received: 0),
    ];

    test('duty days, hours and overtime', () {
      final summary = WorkMonthSummary.from(entries, '2026-12');
      expect(summary.dutyDays, 3);
      expect(summary.basicMinutes, 1800);
      expect(summary.overtimeMinutes, 90);
      expect(summary.totalDutyMinutes, 1890);
      expect(summary.extraJobs, 2);
    });

    test('promised, received and owed only from entered amounts', () {
      final summary = WorkMonthSummary.from(entries, '2026-12');
      expect(summary.promisedMinor, 77000);
      expect(summary.receivedMinor, 65500);
      expect(summary.owedMinor, 17000);
    });

    test('owed by person, biggest first', () {
      final summary = WorkMonthSummary.from([
        ...entries,
        extra(
          '2026-12-21',
          id: 7,
          person: 'Neighbour',
          title: 'Sewing',
          promised: 20000,
          received: 0,
        ),
      ], '2026-12');
      expect(summary.owedByPerson, [
        (person: 'Neighbour', owedMinor: 20000),
        (person: 'Contractor', owedMinor: 17000),
      ]);
    });

    test('total owed covers all months', () {
      expect(WorkMonthSummary.totalOwed(entries), 17000 + 10000);
    });

    test('empty month is all zero', () {
      final summary = WorkMonthSummary.from(entries, '2027-01');
      expect(summary.dutyDays, 0);
      expect(summary.owedMinor, 0);
      expect(summary.owedByPerson, isEmpty);
    });
  });

  group('WorkMath.dutyOn (one duty per date)', () {
    test('finds the duty entry of a date, ignores extra work', () {
      final entries = [
        extra('2026-12-19', id: 1),
        duty('2026-12-19', id: 2, overtime: 60),
      ];
      expect(WorkMath.dutyOn(entries, '2026-12-19')?.id, 2);
      expect(WorkMath.dutyOn(entries, '2026-12-20'), isNull);
    });
  });
}
