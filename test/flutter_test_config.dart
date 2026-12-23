import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Runs before every test file. Screens are tested with the real letters: the
/// ones tests use by default are much wider.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final family in ['Inter', 'Roboto']) {
    final loader = FontLoader(family);
    for (final w in ['Regular', 'SemiBold', 'ExtraBold']) {
      loader.addFont(rootBundle.load('assets/fonts/Inter-$w.ttf'));
    }
    await loader.load();
  }
  await testMain();
}
