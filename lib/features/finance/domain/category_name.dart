/// Rules for a category name. Pure Dart, so it is easy to test.
class CategoryName {
  CategoryName._();

  static const int maxLength = 30;

  /// Trims the ends and turns any run of spaces into one space:
  /// "  Dorji   Tailoring " -> "Dorji Tailoring".
  static String clean(String raw) =>
      raw.trim().replaceAll(RegExp(r'\s+'), ' ');

  /// The text used to compare two names: cleaned and lower case, so
  /// "tailoring", "Tailoring " and "TAILORING" are all the same name.
  static String key(String raw) => clean(raw).toLowerCase();

  /// The message to show for a bad name, or null when the name is fine.
  static String? validate(String raw) {
    final name = clean(raw);
    if (name.isEmpty) return 'Enter a category name';
    if (name.length > maxLength) {
      return 'Use $maxLength characters or fewer';
    }
    return null;
  }
}
