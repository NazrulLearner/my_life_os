/// Exchange-rate maths for remittances. Pure Dart, so it is easy to test.
///
/// The rate (BDT received for 1 QAR sent) is stored as a whole number of
/// MICRO-units: rate 30.255 -> 30255000. We never store the rate as a
/// double, for the same reason money is stored in minor units: doubles
/// make tiny rounding errors, and a rate like 30.255 cannot be held
/// exactly in binary. Six decimal places is far more precision than any
/// exchange house quotes, and whole-number maths is exact and repeatable
/// (the same inputs always give the same received amount, on every phone).
class RemittanceMath {
  RemittanceMath._();

  /// Micro-units in one whole BDT-per-QAR: rate 1.0 -> 1000000.
  static const int microPerRate = 1000000;

  /// Turns rate text typed by the user ("30.25", "30.255") into
  /// micro-units. Returns null when the text is not a valid rate.
  /// Up to 6 decimal places are accepted; more would be lost in storage,
  /// so they are refused instead of silently rounded.
  static int? parseRateToMicro(String input) {
    final text = input.trim();
    final match = RegExp(r'^(\d{1,6})(?:\.(\d{1,6}))?$').firstMatch(text);
    if (match == null) return null;
    final whole = int.parse(match.group(1)!);
    final fraction = (match.group(2) ?? '').padRight(6, '0');
    final micro = whole * microPerRate + int.parse(fraction);
    return micro > 0 ? micro : null;
  }

  /// The message to show under the rate box, or null when it is fine.
  static String? validateRateText(String? value) {
    final text = (value ?? '').trim();
    if (text.isEmpty) return 'Enter the exchange rate';
    if (parseRateToMicro(text) == null) {
      return 'Enter a valid rate, for example 30.25';
    }
    return null;
  }

  /// Micro-units -> plain text for an input box: 30255000 -> "30.255".
  /// Trailing zeros are dropped, so it reads back exactly.
  static String rateToPlainText(int rateMicro) {
    final whole = rateMicro ~/ microPerRate;
    var fraction = (rateMicro % microPerRate).toString().padLeft(6, '0');
    fraction = fraction.replaceFirst(RegExp(r'0+$'), '');
    return fraction.isEmpty ? '$whole' : '$whole.$fraction';
  }

  /// How much arrives at home, in BDT minor units (poisha), for
  /// [amountSentMinor] QAR minor units (dirhams) at [rateMicro].
  ///
  ///   received = sent(QAR) x rate(BDT/QAR)
  ///   in minor units both sides: sentMinor x rateMicro / 1000000
  ///
  /// Rounded half up to the nearest poisha. BigInt is used for the
  /// multiplication so even a very large amount cannot overflow.
  /// The person can still override the result in the form, because the
  /// amount that actually arrives is the truth, not the calculation.
  static int receivedMinorFor({
    required int amountSentMinor,
    required int rateMicro,
  }) {
    if (amountSentMinor <= 0 || rateMicro <= 0) return 0;
    final product =
        BigInt.from(amountSentMinor) * BigInt.from(rateMicro) +
        BigInt.from(microPerRate ~/ 2);
    return (product ~/ BigInt.from(microPerRate)).toInt();
  }
}
