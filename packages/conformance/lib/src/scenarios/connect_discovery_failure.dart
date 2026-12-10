import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.discoveryFailure — discovery fails with the link up → `connect` throws the discovery
/// error and the link is closed; no session remains (B-CN-2).
final Scenario connectDiscoveryFailure = Scenario(
  id: 'connect.discoveryFailure',
  rules: const ['B-CN-2'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!
      ..failNext('discoverServices', kind: FakeErrorKind.gattError, nativeCode: 0x0e);
    await expectLater(
      BleCentral.instance.connect(fakePeer),
      throwsA(isA<BleGattError>().having((e) => e.nativeCode, 'nativeCode', 0x0e)),
    );
    expect(fakePeerOf(fake).connected, isFalse, reason: 'the link is closed');
    expectNoSession('no session after the failure');
  },
);
