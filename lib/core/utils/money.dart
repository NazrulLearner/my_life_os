import '../constants/app_constants.dart';

/// Safe money handling.
///
/// Money is ALWAYS stored as a whole number of "minor units" (dirhams).
///   QAR 12.50  ->  1250
/// We never use double for money, because doubles make tiny rounding errors
/// (for example 0.1 + 0.2 = 0.30000000000000004).
class Money {
  Money._();

  /// Turns text typed by the user ("12.5", "1,250.75") into minor units.
  /// Returns null when the text is not a valid amount.
  ///
  /// Commas are accepted ONLY as thousands separators ("1,250.75").
  /// Something like "12,50" is rejected on purpose: it could mean
  /// 12.50 or 1250, and guessing wrong would silently save the wrong amount.
  static int? parseToMinor(String input) {
    final text = input.trim();

    // Split "1,250.75" into the whole part "1,250" and the decimals "75".
    final dotCount = '.'.allMatches(text).length;
    if (dotCount > 1) return null;
    final dotIndex = text.indexOf('.');
    final whole = dotIndex == -1 ? text : text.substring(0, dotIndex);
    final decimals = dotIndex == -1 ? '' : text.substring(dotIndex);

    // Commas are only allowed in the whole part, in groups of three.
    if (whole.contains(',') &&
        !RegExp(r'^\d{1,3}(,\d{3})+$').hasMatch(whole)) {
      return null;
    }

    final plain = '${whole.replaceAll(',', '')}$decimals';
    // Up to 12 digits, then optionally a dot and 1 or 2 decimal digits.
    final match = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(plain);
    if (match == null) return null;

    final major = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(2, '0');
    return major * AppConstants.minorUnitsPerMajor + int.parse(fraction);
  }

  /// The message to show under an amount box, or null when the text is fine.
  /// Used by every money field so they all give the same messages.
  ///
  /// [allowEmpty] and [allowZero] are for optional fields such as an
  /// account's opening balance.
  static String? validateAmountText(
    String? value, {
    bool allowEmpty = false,
    bool allowZero = false,
  }) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return allowEmpty ? null : 'Enter an amount';
    final minor = parseToMinor(text);
    if (minor == null) {
      return 'Enter a valid amount, for example 1250.50';
    }
    if (minor == 0 && !allowZero) return 'The amount must be greater than zero';
    return null;
  }

  /// Turns minor units into display text: 125075 -> "QAR 1,250.75".
  static String format(
    int minor, {
    String currency = AppConstants.defaultCurrency,
  }) {
    final isNegative = minor < 0;
    final absolute = minor.abs();
    final major = absolute ~/ AppConstants.minorUnitsPerMajor;
    final fraction = (absolute % AppConstants.minorUnitsPerMajor)
        .toString()
        .padLeft(2, '0');
    final sign = isNegative ? '-' : '';
    return '$sign$currency ${_groupThousands(major.toString())}.$fraction';
  }

  /// Turns minor units into plain text for an input box: 125075 -> "1250.75".
  /// No currency and no commas, so it can be read back by [parseToMinor].
  static String toPlainText(int minor) {
    final sign = minor < 0 ? '-' : '';
    final absolute = minor.abs();
    final major = absolute ~/ AppConstants.minorUnitsPerMajor;
    final fraction = (absolute % AppConstants.minorUnitsPerMajor)
        .toString()
        .padLeft(2, '0');
    return '$sign$major.$fraction';
  }

  static String _groupThousands(String digits) {
    final buffer = StringBuffer();
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}
