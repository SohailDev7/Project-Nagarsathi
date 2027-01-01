import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

/// Test-wide setup for every test under `test/`.
///
/// Turn off animations in widget tests. Looping animations (logo, mascot,
/// shimmer) make `pumpAndSettle` wait until it times out, which slows the
/// suite down and causes false failures. Manual screenshot tests set their
/// own flags when they need a specific frame.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  binding.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  await testMain();
}
