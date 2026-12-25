import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/app_lock/presentation/widgets/pin_pad.dart';

void main() {
  testWidgets(
    'PIN pad renders and backspace works with no Overlay ancestor '
    '(lock screen sits above the Navigator in MaterialApp.builder)',
    (tester) async {
      var pin = '12';
      await tester.pumpWidget(
        MaterialApp(
          // Builder output is outside the Navigator, so there is no
          // Overlay ancestor — exactly how the lock screen is shown.
          builder: (context, child) => Material(
            child: StatefulBuilder(
              builder: (context, setState) => PinPad(
                pin: pin,
                onChanged: (value) => setState(() => pin = value),
                onSubmit: () {},
                extraKey: IconButton(
                  onPressed: () {},
                  icon: const Icon(Icons.fingerprint, size: 36),
                ),
              ),
            ),
          ),
          home: const SizedBox.shrink(),
        ),
      );
      await tester.pump();

      // No "No Overlay widget found" red error box.
      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.backspace_outlined), findsOneWidget);
      expect(find.byType(ErrorWidget), findsNothing);

      await tester.tap(find.byIcon(Icons.backspace_outlined));
      await tester.pump();
      expect(pin, '1');
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('5'));
      await tester.pump();
      expect(pin, '15');
    },
  );
}
