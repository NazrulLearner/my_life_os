import 'package:flutter/material.dart';

/// App language. English is the default; Bangla is the owner's choice.
enum AppLanguage {
  en('en'),
  bn('bn');

  const AppLanguage(this.code);
  final String code;

  static AppLanguage fromCode(String? code) =>
      code == 'bn' ? AppLanguage.bn : AppLanguage.en;
}

/// Carries the chosen language down the tree. Widgets that call
/// [LanguageText.tr] rebuild when it changes, so the whole app
/// switches language without restarting or losing the current page.
class LanguageScope extends InheritedWidget {
  const LanguageScope({
    super.key,
    required this.language,
    required super.child,
  });

  final AppLanguage language;

  static AppLanguage of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LanguageScope>()?.language ??
      AppLanguage.en;

  @override
  bool updateShouldNotify(LanguageScope oldWidget) =>
      oldWidget.language != language;
}

extension LanguageText on BuildContext {
  AppLanguage get language => LanguageScope.of(this);
  bool get isBangla => language == AppLanguage.bn;

  /// Pick the text for the chosen language: tr('Settings', 'সেটিংস').
  /// Numbers and dates stay in Western digits in both languages.
  String tr(String english, String bangla) => isBangla ? bangla : english;
}
