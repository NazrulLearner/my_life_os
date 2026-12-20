/// Turns technical errors into short messages a person can understand.
class ErrorText {
  ErrorText._();

  static const int _maxDetailLength = 120;

  /// Example: friendly(error, action: 'save the transaction')
  /// -> "Could not save the transaction. Please try again."
  /// Plain-words errors written for the person (our own exceptions)
  /// keep their message; raw database/system errors are NOT shown,
  /// because they can contain SQL and personal values.
  static String friendly(Object error, {required String action}) {
    final base = 'Could not $action. Please try again.';
    if (!_isPlainWords(error)) return base;
    var detail = error.toString().trim();
    for (final prefix in const ['Exception: ', 'Bad state: ']) {
      if (detail.startsWith(prefix)) detail = detail.substring(prefix.length);
    }
    detail = detail.replaceAll(RegExp(r'\s+'), ' ');
    if (detail.length > _maxDetailLength) {
      detail = '${detail.substring(0, _maxDetailLength)}...';
    }
    return detail.isEmpty ? base : '$base (Details: $detail)';
  }

  /// Our own exception types carry messages written for the person.
  /// Everything else (database, file system, plugin errors) stays
  /// hidden behind the generic message above.
  static bool _isPlainWords(Object error) {
    final name = error.runtimeType.toString();
    if (name == 'DatabaseTooNewException' ||
        name == 'MigrationCheckException') {
      return true;
    }
    return name.endsWith('Exception') &&
        !name.contains('Database') &&
        !name.contains('FileSystem') &&
        !name.contains('Platform') &&
        !name.contains('Sqflite');
  }
}
