import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/remittance.dart';
import 'package:my_life_os/features/finance/domain/remittance_math.dart';

void main() {
  group('RemittanceMath.parseRateToMicro', () {
    test('whole and decimal rates become micro-units', () {
      expect(RemittanceMath.parseRateToMicro('30'), 30000000);
      expect(RemittanceMath.parseRateToMicro('30.25'), 30250000);
      expect(RemittanceMath.parseRateToMicro('30.255'), 30255000);
      expect(RemittanceMath.parseRateToMicro(' 30.255000 '), 30255000);
      expect(RemittanceMath.parseRateToMicro('0.5'), 500000);
    });

    test('bad rates are refused, never guessed', () {
      expect(RemittanceMath.parseRateToMicro(''), isNull);
      expect(RemittanceMath.parseRateToMicro('0'), isNull);
      expect(RemittanceMath.parseRateToMicro('0.0'), isNull);
      expect(RemittanceMath.parseRateToMicro('-30.25'), isNull);
      expect(RemittanceMath.parseRateToMicro('30,25'), isNull);
      expect(RemittanceMath.parseRateToMicro('abc'), isNull);
      // More than 6 decimals would be lost in storage: refuse, not round.
      expect(RemittanceMath.parseRateToMicro('30.1234567'), isNull);
    });

    test('rate text round-trips exactly', () {
      for (final text in ['30', '30.25', '30.255', '29.9', '0.5']) {
        final micro = RemittanceMath.parseRateToMicro(text)!;
        expect(RemittanceMath.rateToPlainText(micro), text);
      }
    });
  });

  group('RemittanceMath.receivedMinorFor', () {
    test('sent x rate, in minor units on both sides', () {
      // QAR 1,000.00 at 30.25 BDT/QAR -> BDT 30,250.00
      expect(
        RemittanceMath.receivedMinorFor(
          amountSentMinor: 100000,
          rateMicro: 30250000,
        ),
        3025000,
      );
      // QAR 500.50 at 30 -> BDT 15,015.00
      expect(
        RemittanceMath.receivedMinorFor(
          amountSentMinor: 50050,
          rateMicro: 30000000,
        ),
        1501500,
      );
    });

    test('rounds half up to the nearest poisha', () {
      // QAR 0.01 at 30.255 -> BDT 0.30255 -> 30 poisha (0.30)
      expect(
        RemittanceMath.receivedMinorFor(
          amountSentMinor: 1,
          rateMicro: 30255000,
        ),
        30,
      );
      // QAR 0.02 at 30.255 -> BDT 0.6051 -> 61 poisha (0.61)
      expect(
        RemittanceMath.receivedMinorFor(
          amountSentMinor: 2,
          rateMicro: 30255000,
        ),
        61,
      );
      // Exactly half a poisha rounds up: QAR 0.01 at 0.5 -> BDT 0.005 -> 1
      expect(
        RemittanceMath.receivedMinorFor(amountSentMinor: 1, rateMicro: 500000),
        1,
      );
    });

    test('zero or negative inputs give zero, never a crash', () {
      expect(
        RemittanceMath.receivedMinorFor(
          amountSentMinor: 0,
          rateMicro: 30000000,
        ),
        0,
      );
      expect(
        RemittanceMath.receivedMinorFor(amountSentMinor: 1000, rateMicro: 0),
        0,
      );
    });

    test('very large amounts do not overflow', () {
      // QAR 999,999,999.99 at 30.255: the raw product overflows 64-bit
      // ints, so this only works because the maths uses BigInt.
      final received = RemittanceMath.receivedMinorFor(
        amountSentMinor: 99999999999,
        rateMicro: 30255000,
      );
      expect(received, 3025499999970);
    });
  });

  group('RemittanceSummary', () {
    Remittance item(
      String sentOn,
      int sentMinor,
      int receivedMinor, {
      RemittanceStatus status = RemittanceStatus.received,
    }) {
      return Remittance(
        id: 1,
        receiverName: 'Family',
        amountSentMinor: sentMinor,
        feeMinor: 1500,
        exchangeRateMicro: 30000000,
        amountReceivedMinor: receivedMinor,
        method: RemittanceMethod.exchangeHouse,
        status: status,
        sentOn: sentOn,
        accountId: 1,
        accountName: 'Cash',
      );
    }

    test('month and year totals count by sent date, fees excluded', () {
      final summary = RemittanceSummary.from([
        item('2026-12-05', 100000, 3000000), // this month
        item('2026-12-20', 50000, 1500000), // this month
        item('2026-11-15', 70000, 2100000), // this year, last month
        item('2025-12-15', 90000, 2700000), // last year
      ], '2026-12-20');
      expect(summary.thisMonthSentMinor, 150000);
      expect(summary.thisYearSentMinor, 220000);
      expect(summary.totalReceivedMinor, 9300000);
    });

    test('future sends and not-yet-received amounts are not counted', () {
      final summary = RemittanceSummary.from([
        item('2026-12-25', 100000, 3000000), // future: not sent yet
        item(
          '2026-12-10',
          50000,
          1500000,
          status: RemittanceStatus.sent, // sent, not received yet
        ),
      ], '2026-12-20');
      expect(summary.thisMonthSentMinor, 50000);
      expect(summary.totalReceivedMinor, 0);
    });

    test('empty list gives zero totals', () {
      final summary = RemittanceSummary.from(const [], '2026-12-20');
      expect(summary.thisMonthSentMinor, 0);
      expect(summary.thisYearSentMinor, 0);
      expect(summary.totalReceivedMinor, 0);
    });
  });
}
