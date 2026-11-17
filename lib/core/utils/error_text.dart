/// Turns technical errors into short messages a person can understand.
class ErrorText {
  ErrorText._();

  static const int _maxDetailLength = 120;

  /// Example: friendly(error, action: 'save the transaction')
  /// -> "Could not save the transaction. Your data was not changed.
  ///     Please try again. (Details: ...)"
  static String friendly(Object error, {required String action}) {
    var detail = error.toString().trim();
    for (final prefix in const ['Exception: ', 'Bad state: ']) {
      if (detail.startsWith(prefix)) detail = detail.substring(prefix.length);
    }
    detail = detail.replaceAll(RegExp(r'\s+'), ' ');
    if (detail.length > _maxDetailLength) {
      detail = '${detail.substring(0, _maxDetailLength)}...';
    }
    final base = 'Could not $action. Please try again.';
    return detail.isEmpty ? base : '$base (Details: $detail)';
  }
}
