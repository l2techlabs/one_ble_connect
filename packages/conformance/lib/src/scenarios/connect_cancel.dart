import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';
import 'connect_timeout.dart' show absent;

/// connect.cancel — `cancelConnect(id)` while `connect(id)` is pending → `BleCancelled`, the
/// native attempt is cancelled, no session remains (B-CN-4). F: the peer stops advertising; E: an
/// address nothing advertises on.
final Scenario connectCancel = Scenario(
  id: 'connect.cancel',
  rules: const ['B-CN-4'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    final fake = ctx.fake;
    final id = fake == null ? absent : fakePeer;
    if (fake != null) fakePeerOf(fake).advertising = false;
    final central = BleCentral.instance;
    final pending = central.connect(id);
    final failed = expectLater(pending, throwsA(isA<BleCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(central.sessions.single.state, SessionState.connecting);
    await central.cancelConnect(id);
    await failed;
    expectNoSession('no session after the cancel');
    if (fake != null) {
      expect(nativeCount(fake, 'disconnect'), 1, reason: 'the native attempt was cancelled');
      final peer = fakePeerOf(fake)..advertising = true;
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(peer.connected, isFalse, reason: 'the cancelled attempt does not connect later');
    }
  },
);
