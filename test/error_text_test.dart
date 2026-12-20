import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/utils/error_text.dart';

void main() {
  group('ErrorText.friendly', () {
    test('starts with what could not be done', () {
      final text = ErrorText.friendly(
        Exception('disk is full'),
        action: 'save the transaction',
      );
      expect(text, startsWith('Could not save the transaction.'));
      expect(text, contains('Please try again.'));
    });

    test('removes the technical "Exception: " prefix', () {
      final text = ErrorText.friendly(Exception('boom'), action: 'save');
      expect(text, contains('(Details: boom)'));
      expect(text, isNot(contains('Exception:')));
    });

    test('hides raw errors that were not written for the person', () {
      // Database/system errors can contain SQL and personal values.
      final text = ErrorText.friendly(
        'DatabaseException: INSERT INTO transactions VALUES (secret)',
        action: 'save',
      );
      expect(text, 'Could not save. Please try again.');
      expect(text, isNot(contains('secret')));
    });

    test('has no details part when the error text is empty', () {
      expect(
        ErrorText.friendly('', action: 'load accounts'),
        'Could not load accounts. Please try again.',
      );
    });
  });
}
