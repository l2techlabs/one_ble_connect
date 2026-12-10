import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.failure — a link drop before `connect()` completes → `BleConnectionFailed` with
/// `nativeCode` set (the value is recorded, not pinned) and the device id; no session remains
/// (B-CN-3). The peer accepts the link and terminates it before the ATT MTU exchange (control point
/// "reject connections", HCI 0x13).
///
/// E sends the command over a first connection, which needs `BleSession.write` (T-208b); until then
/// the scenario fails on E with that reason instead of passing silently.
final Scenario connectFailure = Scenario(
  id: 'connect.failure',
  rules: const ['B-CN-3'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    final fake = ctx.fake;
    if (fake == null) {
      fail('connect.failure on E needs BleSession.write for the control point (T-208b)');
    }
    await fakeCommand(fake, const [cmdRejectConnections, 1]);
    BleConnectionFailed? error;
    try {
      await BleCentral.instance.connect(fakePeer);
    } on BleConnectionFailed catch (e) {
      error = e;
    }
    expect(error, isA<BleConnectionFailed>(), reason: 'the link drop fails connect');
    expect(error!.nativeCode, isNotNull, reason: 'the native status is kept');
    expect(error.id, fakePeer);
    expectNoSession('no session after the failure');
    expect(fakePeerOf(fake).connected, isFalse);
  },
);
