import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/utils/money.dart';

void main() {
  group('Money.parseToMinor', () {
    test('converts whole and decimal amounts', () {
      expect(Money.parseToMinor('12'), 1200);
      expect(Money.parseToMinor('12.5'), 1250);
      expect(Money.parseToMinor('12.05'), 1205);
      expect(Money.parseToMinor('0'), 0);
    });

    test('accepts thousands separators and spaces', () {
      expect(Money.parseToMinor('1,250.75'), 125075);
      expect(Money.parseToMinor('  99.99 '), 9999);
    });

    test('accepts commas only as thousands separators', () {
      expect(Money.parseToMinor('1,234'), 123400);
      expect(Money.parseToMinor('1,234,567.8'), 123456780);
      expect(Money.parseToMinor('999'), 99900);
    });

    test('rejects commas that could be a decimal comma or misplaced', () {
      expect(Money.parseToMinor('12,50'), isNull);
      expect(Money.parseToMinor('1,2,3'), isNull);
      expect(Money.parseToMinor('1,23'), isNull);
      expect(Money.parseToMinor('1234,567'), isNull);
      expect(Money.parseToMinor(',500'), isNull);
      expect(Money.parseToMinor('1,234.5,6'), isNull);
      expect(Money.parseToMinor('1.234,56'), isNull);
    });

    test('rejects invalid input', () {
      expect(Money.parseToMinor(''), isNull);
      expect(Money.parseToMinor('abc'), isNull);
      expect(Money.parseToMinor('12.345'), isNull);
      expect(Money.parseToMinor('-5'), isNull);
      expect(Money.parseToMinor('1.2.3'), isNull);
      expect(Money.parseToMinor('.'), isNull);
      expect(Money.parseToMinor('5.'), isNull);
      expect(Money.parseToMinor('.5'), isNull);
      expect(Money.parseToMinor('1234567890123'), isNull); // 13 digits
    });
  });

  group('Money.format', () {
    test('formats with currency and thousands separators', () {
      expect(Money.format(125075), 'QAR 1,250.75');
      expect(Money.format(5), 'QAR 0.05');
      expect(Money.format(0), 'QAR 0.00');
      expect(Money.format(100000000), 'QAR 1,000,000.00');
    });

    test('formats negative amounts', () {
      expect(Money.format(-1250), '-QAR 12.50');
    });
  });

  group('Money.toPlainText', () {
    test('formats amounts for an input box', () {
      expect(Money.toPlainText(125075), '1250.75');
      expect(Money.toPlainText(5), '0.05');
      expect(Money.toPlainText(0), '0.00');
    });

    test('can be read back by parseToMinor', () {
      expect(Money.parseToMinor(Money.toPlainText(98765)), 98765);
    });
  });

  group('Money.validateAmountText', () {
    test('asks for an amount when empty', () {
      expect(Money.validateAmountText(''), 'Enter an amount');
      expect(Money.validateAmountText('   '), 'Enter an amount');
      expect(Money.validateAmountText(null), 'Enter an amount');
    });

    test('rejects text that is not an amount', () {
      const message = 'Enter a valid amount, for example 1250.50';
      expect(Money.validateAmountText('abc'), message);
      expect(Money.validateAmountText('12.345'), message);
      expect(Money.validateAmountText('12,50'), message);
    });

    test('rejects zero by default', () {
      const message = 'The amount must be greater than zero';
      expect(Money.validateAmountText('0'), message);
      expect(Money.validateAmountText('0.00'), message);
    });

    test('accepts a normal amount', () {
      expect(Money.validateAmountText('0.01'), isNull);
      expect(Money.validateAmountText('1,250.50'), isNull);
    });

    test('optional field: empty and zero are allowed, nonsense is not', () {
      expect(Money.validateAmountText('', allowEmpty: true, allowZero: true), isNull);
      expect(Money.validateAmountText('0', allowEmpty: true, allowZero: true), isNull);
      expect(Money.validateAmountText('x', allowEmpty: true, allowZero: true), isNotNull);
    });
  });
}
