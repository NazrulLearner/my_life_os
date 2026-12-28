import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/i18n/language_scope.dart';
import 'double_back_to_exit.dart';

/// The frame around every main screen: content on top, tab bar at the bottom.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    // Back on another tab returns to Dashboard; back on Dashboard
    // needs a second press within 2 seconds to exit, so one
    // accidental tap never leaves the app.
    return DoubleBackToExit(
      isAtDashboard: navigationShell.currentIndex == 0,
      onBackToDashboard: () => navigationShell.goBranch(0),
      child: Scaffold(
        body: navigationShell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: navigationShell.currentIndex,
          onDestinationSelected: (index) => navigationShell.goBranch(
            index,
            // Tapping the current tab again returns to its first screen.
            initialLocation: index == navigationShell.currentIndex,
          ),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.dashboard_outlined),
              selectedIcon: const Icon(Icons.dashboard),
              label: context.tr('Dashboard', 'হোম'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: const Icon(Icons.account_balance_wallet),
              label: context.tr('Finance', 'হিসাব'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.checklist_outlined),
              selectedIcon: const Icon(Icons.checklist),
              label: context.tr('Planner', 'পরিকল্পনা'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.apps_outlined),
              selectedIcon: const Icon(Icons.apps),
              label: context.tr('More', 'আরও'),
            ),
          ],
        ),
      ),
    );
  }
}
