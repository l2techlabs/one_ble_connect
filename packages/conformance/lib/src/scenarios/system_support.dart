import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

// Shared by the central.system* scenarios.

/// Whether the target behaves as iOS: on F the fake's profile, elsewhere the device.
bool isIos(ScenarioContext ctx) =>
    ctx.fake?.profile.isIos ?? defaultTargetPlatform == TargetPlatform.iOS;

/// F only: switches the fake to [profile]. The core recomputes capabilities when the radio comes
/// back on (B-LC-4), so the radio is cycled: call it with no session open.
Future<void> useProfile(FakeBle fake, FakeProfile profile) async {
  fake
    ..profile = profile
    ..nativeAdapterState = AdapterState.poweredOff
    ..nativeAdapterState = AdapterState.poweredOn;
  await Future<void>.delayed(Duration.zero);
}

/// Polls [condition] every 10 ms until it holds; a [TestFailure] naming [reason] after [timeout]
/// (counted in polls, so it holds on fake time too).
Future<void> pollUntil(
  bool Function() condition, {
  required String reason,
  Duration timeout = const Duration(seconds: 5),
}) async {
  const step = Duration(milliseconds: 10);
  var waited = Duration.zero;
  while (!condition()) {
    if (waited >= timeout) throw TestFailure('Timed out after $timeout: $reason');
    await Future<void>.delayed(step);
    waited += step;
  }
}
