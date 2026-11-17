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

    test('shortens very long details', () {
      final text = ErrorText.friendly('x' * 500, action: 'save');
      expect(text.length, lessThan(250));
      expect(text, endsWith('...)'));
    });

    test('has no details part when the error text is empty', () {
      expect(
        ErrorText.friendly('', action: 'load accounts'),
        'Could not load accounts. Please try again.',
      );
    });
  });
}
