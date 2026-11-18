import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/utils/app_dates.dart';

void main() {
  group('AppDates', () {
    test('toDb pads the month and day', () {
      expect(AppDates.toDb(DateTime(2026, 3, 5)), '2026-03-05');
      expect(AppDates.toDb(DateTime(2026, 11, 13)), '2026-11-13');
    });

    test('fromDb reads a saved date', () {
      expect(AppDates.fromDb('2026-11-13'), DateTime(2026, 11, 13));
      expect(AppDates.fromDb('2026-03-05'), DateTime(2026, 3, 5));
    });

    test('display shows day, month name and year', () {
      expect(AppDates.display(DateTime(2026, 11, 13)), '13 Nov 2026');
      expect(AppDates.display(DateTime(2026, 1, 5)), '5 Jan 2026');
    });

    test('today is a valid date text', () {
      expect(AppDates.today(), matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')));
    });

    test('date text compares correctly as text', () {
      expect('2026-11-20'.compareTo('2026-11-13') > 0, isTrue);
      expect('2026-12-01'.compareTo('2026-11-30') > 0, isTrue);
      expect('2027-01-01'.compareTo('2026-12-31') > 0, isTrue);
    });

    test('startOfWeek / endOfWeek give Monday and Sunday', () {
      // 13 Nov 2026 is a Friday.
      expect(AppDates.startOfWeek(DateTime(2026, 11, 13)), DateTime(2026, 11, 9));
      expect(AppDates.endOfWeek(DateTime(2026, 11, 13)), DateTime(2026, 11, 15));
      // A Monday is its own start, a Sunday its own end.
      expect(AppDates.startOfWeek(DateTime(2026, 11, 9)), DateTime(2026, 11, 9));
      expect(AppDates.endOfWeek(DateTime(2026, 11, 15)), DateTime(2026, 11, 15));
    });

    test('a week can cross a month and a year boundary', () {
      expect(AppDates.startOfWeek(DateTime(2026, 12, 1)), DateTime(2026, 11, 30));
      expect(AppDates.endOfWeek(DateTime(2026, 12, 31)), DateTime(2027, 1, 3));
    });

    test('startOfMonth / endOfMonth cover the whole month', () {
      expect(AppDates.startOfMonth(DateTime(2026, 11, 13)), DateTime(2026, 11, 1));
      expect(AppDates.endOfMonth(DateTime(2026, 11, 13)), DateTime(2026, 11, 30));
      expect(AppDates.endOfMonth(DateTime(2026, 12, 5)), DateTime(2026, 12, 31));
      expect(AppDates.endOfMonth(DateTime(2028, 2, 10)), DateTime(2028, 2, 29));
      expect(AppDates.endOfMonth(DateTime(2026, 2, 10)), DateTime(2026, 2, 28));
    });

    test('isValidDbDate accepts only real calendar dates', () {
      expect(AppDates.isValidDbDate('2026-11-15'), isTrue);
      expect(AppDates.isValidDbDate('2028-02-29'), isTrue);
      expect(AppDates.isValidDbDate('2026-02-29'), isFalse);
      expect(AppDates.isValidDbDate('2026-02-30'), isFalse);
      expect(AppDates.isValidDbDate('2026-13-01'), isFalse);
      expect(AppDates.isValidDbDate('2026-00-10'), isFalse);
      expect(AppDates.isValidDbDate('2026-11-31'), isFalse);
      expect(AppDates.isValidDbDate('2026-1-5'), isFalse);
      expect(AppDates.isValidDbDate('2026-11-15 '), isFalse);
      expect(AppDates.isValidDbDate(''), isFalse);
    });

    test('daysBetween counts whole days, negative when earlier', () {
      expect(AppDates.daysBetween('2026-11-15', '2026-11-15'), 0);
      expect(AppDates.daysBetween('2026-11-15', '2026-11-16'), 1);
      expect(AppDates.daysBetween('2026-11-15', '2026-11-14'), -1);
      expect(AppDates.daysBetween('2026-11-15', '2027-01-01'), 47);
      expect(AppDates.daysBetween('2028-02-28', '2028-03-01'), 2);
      expect(AppDates.daysBetween('2026-02-28', '2026-03-01'), 1);
    });
  });

  group('AppDates.addDays', () {
    test('crosses month and year ends', () {
      expect(AppDates.addDays('2026-11-30', 1), '2026-12-01');
      expect(AppDates.addDays('2026-12-31', 1), '2027-01-01');
      expect(AppDates.addDays('2026-03-01', -1), '2026-02-28');
      expect(AppDates.addDays('2028-02-28', 1), '2028-02-29');
      expect(AppDates.addDays('2026-11-17', 0), '2026-11-17');
    });
  });
}
