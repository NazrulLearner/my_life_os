import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/core/i18n/language_scope.dart';
import 'package:my_life_os/shared/widgets/double_back_to_exit.dart';

void main() {
  Future<void> pressBack(WidgetTester tester) async {
    // What the Android back button does.
    await tester.binding.handlePopRoute();
    await tester.pump();
  }

  Widget app({
    required bool isAtDashboard,
    required VoidCallback onBackToDashboard,
    required VoidCallback exitApp,
    AppLanguage language = AppLanguage.en,
    DateTime Function()? now,
  }) {
    return MaterialApp(
      home: LanguageScope(
        language: language,
        child: DoubleBackToExit(
          isAtDashboard: isAtDashboard,
          onBackToDashboard: onBackToDashboard,
          exitApp: exitApp,
          now: now,
          child: const Scaffold(body: Text('home')),
        ),
      ),
    );
  }

  testWidgets('first back on dashboard warns, second within 2s exits', (
    tester,
  ) async {
    var exits = 0;
    await tester.pumpWidget(
      app(
        isAtDashboard: true,
        onBackToDashboard: () {},
        exitApp: () => exits++,
      ),
    );

    await pressBack(tester);
    expect(find.text('Press back again to exit'), findsOneWidget);
    expect(exits, 0);

    await tester.pump(const Duration(seconds: 1));
    await pressBack(tester);
    expect(exits, 1);
  });

  testWidgets('second back after the window warns again, does not exit', (
    tester,
  ) async {
    var exits = 0;
    var clock = DateTime(2026, 12, 28, 4);
    await tester.pumpWidget(
      app(
        isAtDashboard: true,
        onBackToDashboard: () {},
        exitApp: () => exits++,
        now: () => clock,
      ),
    );

    await pressBack(tester);
    clock = clock.add(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    await pressBack(tester);
    expect(exits, 0);
    expect(find.text('Press back again to exit'), findsOneWidget);
  });

  testWidgets('back on another tab returns to dashboard, never exits', (
    tester,
  ) async {
    var exits = 0;
    var toDashboard = 0;
    await tester.pumpWidget(
      app(
        isAtDashboard: false,
        onBackToDashboard: () => toDashboard++,
        exitApp: () => exits++,
      ),
    );

    await pressBack(tester);
    await pressBack(tester);
    expect(toDashboard, 2);
    expect(exits, 0);
    expect(find.text('Press back again to exit'), findsNothing);
  });

  testWidgets('warning is in Bangla when Bangla is chosen', (tester) async {
    await tester.pumpWidget(
      app(
        isAtDashboard: true,
        onBackToDashboard: () {},
        exitApp: () {},
        language: AppLanguage.bn,
      ),
    );

    await pressBack(tester);
    expect(find.text('বের হতে আবার back চাপুন'), findsOneWidget);
  });
}
