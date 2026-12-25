import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/features/backup/presentation/widgets/password_text_field.dart';

void main() {
  test('backup password minimum is 6 characters', () {
    expect(backupPasswordMinLength, 6);
    expect('123456'.length >= backupPasswordMinLength, isTrue);
    expect('12345'.length >= backupPasswordMinLength, isFalse);
  });

  testWidgets('eye icon shows and hides the password', (tester) async {
    final controller = TextEditingController(text: '123456');
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PasswordTextField(
            controller: controller,
            labelText: 'Password (optional)',
            helperText: 'At least $backupPasswordMinLength characters',
          ),
        ),
      ),
    );

    TextField field() => tester.widget<TextField>(find.byType(TextField));

    // Starts hidden, with the show eye and the 6-character hint.
    expect(field().obscureText, isTrue);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
    expect(find.text('At least 6 characters'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility));
    await tester.pump();
    expect(field().obscureText, isFalse);
    expect(find.byIcon(Icons.visibility_off), findsOneWidget);

    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();
    expect(field().obscureText, isTrue);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });
}
