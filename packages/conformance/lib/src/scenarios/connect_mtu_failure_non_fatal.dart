import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.mtuFailureNonFatal — the MTU request fails → `connect` still completes, discovery ran,
/// the session is `connected` (B-CN-2, D-23).
final Scenario connectMtuFailureNonFatal = Scenario(
  id: 'connect.mtuFailureNonFatal',
  rules: const ['B-CN-2'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!..failNext('requestMtu', kind: FakeErrorKind.gattError, nativeCode: 0x81);
    final session = await BleCentral.instance.connect(fakePeer);
    try {
      expect(session.state, SessionState.connected);
      expect(nativeCount(fake, 'requestMtu'), 1, reason: 'the request was made and failed');
      expect(nativeCount(fake, 'discoverServices'), 1, reason: 'discovery still ran');
    } finally {
      await session.disconnect();
    }
  },
);
