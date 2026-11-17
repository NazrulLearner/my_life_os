import 'package:flutter_test/flutter_test.dart';
import 'package:my_life_os/app.dart';

void main() {
  test('MyLifeOsApp root widget can be created', () {
    const app = MyLifeOsApp();

    expect(app, isA<MyLifeOsApp>());
  });
}
