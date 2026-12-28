import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/i18n/language_scope.dart';

/// Guards the main (tab) screens against an accidental exit.
///
/// The owner kept leaving the app with a single Android back press, so:
/// - back on another tab first returns to the Dashboard tab;
/// - back on the Dashboard shows "Press back again to exit";
/// - a second back press within [window] really exits.
///
/// Screens pushed on top of the tabs (forms, Backup, Settings, ...)
/// are separate routes, so back there still navigates back normally
/// and never reaches this guard. Exiting finishes the activity, so
/// the next cold start opens on the Dashboard (the router's
/// initialLocation) instead of the last page.
class DoubleBackToExit extends StatefulWidget {
  const DoubleBackToExit({
    super.key,
    required this.isAtDashboard,
    required this.onBackToDashboard,
    required this.child,
    this.window = const Duration(seconds: 2),
    this.exitApp,
    this.now,
  });

  /// True when the Dashboard tab is the one showing.
  final bool isAtDashboard;

  /// Called when back is pressed on another tab.
  final VoidCallback onBackToDashboard;

  final Widget child;

  /// How soon the second back press must come to exit.
  final Duration window;

  /// How to exit; defaults to [SystemNavigator.pop]. Injectable
  /// for tests, which must not really close the app.
  final VoidCallback? exitApp;

  /// Clock, injectable for tests. Defaults to [DateTime.now].
  final DateTime Function()? now;

  @override
  State<DoubleBackToExit> createState() => _DoubleBackToExitState();
}

class _DoubleBackToExitState extends State<DoubleBackToExit> {
  DateTime? _lastBackPress;

  void _handleBack() {
    if (!widget.isAtDashboard) {
      _lastBackPress = null;
      widget.onBackToDashboard();
      return;
    }
    final now = (widget.now ?? DateTime.now)();
    final last = _lastBackPress;
    if (last != null && now.difference(last) <= widget.window) {
      _lastBackPress = null;
      (widget.exitApp ?? SystemNavigator.pop)();
      return;
    }
    _lastBackPress = now;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            context.tr('Press back again to exit', 'বের হতে আবার back চাপুন'),
          ),
          duration: widget.window,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) _handleBack();
      },
      child: widget.child,
    );
  }
}
