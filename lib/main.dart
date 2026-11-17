import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  // Must run before using any plugin (like the database) before runApp().
  WidgetsFlutterBinding.ensureInitialized();

  // ProviderScope is where Riverpod keeps all the app's shared state.
  runApp(const ProviderScope(child: MyLifeOsApp()));
}
