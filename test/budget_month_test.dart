import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/budget_month.dart';

void main() {
  group('BudgetMonth.tryParse', () {
    test('accepts every real month 01 to 12', () {
      for (var m = 1; m <= 12; m++) {
        final text = '2026-${m.toString().padLeft(2, '0')}';
        expect(BudgetMonth.tryParse(text)?.month, m, reason: text);
      }
    });

    test('rejects months that are not 01 to 12', () {
      for (final text in ['2026-00', '2026-13', '2026-19', '2026-20', '2026-99']) {
        expect(BudgetMonth.tryParse(text), isNull, reason: text);
      }
    });

    test('rejects the wrong shape', () {
      for (final text in [
        '', '2026', '2026-1', '2026-011', '26-11', '2026/11',
        '2026-11-05', ' 2026-11', '2026-11 ', 'abcd-ef', '2026-1a',
      ]) {
        expect(BudgetMonth.tryParse(text), isNull, reason: '"$text"');
      }
    });

    test('rejects years outside 2000 to 2100', () {
      expect(BudgetMonth.tryParse('1999-12'), isNull);
      expect(BudgetMonth.tryParse('2101-01'), isNull);
      expect(BudgetMonth.tryParse('2000-01'), isNotNull);
      expect(BudgetMonth.tryParse('2100-12'), isNotNull);
    });
  });

  group('BudgetMonth', () {
    test('the constructor refuses an impossible month', () {
      expect(() => BudgetMonth(2026, 0), throwsArgumentError);
      expect(() => BudgetMonth(2026, 13), throwsArgumentError);
      expect(() => BudgetMonth(1999, 5), throwsArgumentError);
    });

    test('key and label', () {
      final month = BudgetMonth(2026, 3);
      expect(month.key, '2026-03');
      expect(month.label, 'March 2026');
      expect(month.startDate, '2026-03-01');
    });

    test('endDate is the real last day of the month', () {
      expect(BudgetMonth(2026, 11).endDate, '2026-11-30');
      expect(BudgetMonth(2026, 12).endDate, '2026-12-31');
      expect(BudgetMonth(2026, 2).endDate, '2026-02-28');
      expect(BudgetMonth(2028, 2).endDate, '2028-02-29');
    });

    test('previous and next cross the year boundary', () {
      expect(BudgetMonth(2026, 1).previous, BudgetMonth(2025, 12));
      expect(BudgetMonth(2026, 12).next, BudgetMonth(2027, 1));
      expect(BudgetMonth(2026, 6).previous, BudgetMonth(2026, 5));
      expect(BudgetMonth(2026, 6).next, BudgetMonth(2026, 7));
    });

    test('there is nothing before 2000-01 or after 2100-12', () {
      expect(BudgetMonth(2000, 1).previous, isNull);
      expect(BudgetMonth(2000, 1).hasPrevious, isFalse);
      expect(BudgetMonth(2100, 12).next, isNull);
      expect(BudgetMonth(2100, 12).hasNext, isFalse);
    });

    test('months with the same year and month are equal', () {
      expect(BudgetMonth(2026, 11), BudgetMonth(2026, 11));
      expect(BudgetMonth(2026, 11).hashCode, BudgetMonth(2026, 11).hashCode);
      expect(BudgetMonth(2026, 11) == BudgetMonth(2026, 10), isFalse);
      expect(BudgetMonth.fromDate(DateTime(2026, 11, 20)), BudgetMonth(2026, 11));
    });
  });

  group('phase and spending window (today = 2026-11-15)', () {
    const today = '2026-11-15';

    test('a past month counts the WHOLE month', () {
      final month = BudgetMonth(2026, 10);
      expect(month.phaseFor(today), BudgetMonthPhase.past);
      final window = month.spendingWindow(today)!;
      expect(window.start, '2026-10-01');
      expect(window.end, '2026-10-31');
    });

    test('a past month in an earlier year also counts fully', () {
      final window = BudgetMonth(2025, 12).spendingWindow(today)!;
      expect(window.start, '2025-12-01');
      expect(window.end, '2025-12-31');
    });

    test('the current month counts only up to today', () {
      final month = BudgetMonth(2026, 11);
      expect(month.phaseFor(today), BudgetMonthPhase.current);
      final window = month.spendingWindow(today)!;
      expect(window.start, '2026-11-01');
      expect(window.end, '2026-11-15');
    });

    test('on the last day of the month the whole month counts', () {
      final window = BudgetMonth(2026, 11).spendingWindow('2026-11-30')!;
      expect(window.end, '2026-11-30');
    });

    test('a future month counts nothing', () {
      for (final month in [BudgetMonth(2026, 12), BudgetMonth(2027, 1), BudgetMonth(2030, 6)]) {
        expect(month.phaseFor(today), BudgetMonthPhase.future);
        expect(month.spendingWindow(today), isNull);
      }
    });
  });
}
