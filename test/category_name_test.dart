import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/finance/domain/category_name.dart';

void main() {
  group('CategoryName', () {
    test('clean trims and collapses spaces', () {
      expect(CategoryName.clean('  Dorji   Tailoring '), 'Dorji Tailoring');
      expect(CategoryName.clean('Salary'), 'Salary');
    });

    test('key ignores case and extra spaces', () {
      expect(CategoryName.key(' DORJI  tailoring '),
          CategoryName.key('dorji tailoring'));
      expect(CategoryName.key('Salary'), isNot(CategoryName.key('Salary 2')));
    });

    test('validate rejects empty and too long names', () {
      expect(CategoryName.validate(''), isNotNull);
      expect(CategoryName.validate('    '), isNotNull);
      expect(CategoryName.validate('x' * 31), isNotNull);
      expect(CategoryName.validate('x' * 30), isNull);
      expect(CategoryName.validate('Dorji tailoring'), isNull);
    });
  });
}
