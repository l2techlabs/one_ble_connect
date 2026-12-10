import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';
import 'scan_support.dart' show peerService;
import 'system_support.dart';

/// central.systemConnected — while the peer is connected, `systemConnectedDevices` lists it (iOS
/// with `withServices: [OBC-CONF]`); on iOS an empty `withServices` is a `BleInvalidArgument`
/// before any native call. F runs the Android profile, then the iOS one, and also checks a device
/// connected by "another app" (`systemConnected`) and the iOS service match.
final Scenario centralSystemConnected = Scenario(
  id: 'central.systemConnected',
  rules: const [],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final id = await peerId(ctx);
    const other = DeviceId('fake-other-app');
    ctx.fake?.addPeripheral(
      VirtualPeripheral(
        id: other,
        name: 'Other app',
        services: [VirtualService(uuid: BleUuid.short(0x180d))],
      )..systemConnected = true,
    );

    Future<void> check() async {
      final ios = isIos(ctx);
      final session = await central.connect(id);
      try {
        final found = await central.systemConnectedDevices(withServices: [peerService]);
        expect(found.map((d) => d.id), contains(id), reason: 'connected, with OBC-CONF');
        if (ios) {
          ctx.fake?.clearCalls();
          await expectLater(central.systemConnectedDevices(), throwsA(isA<BleInvalidArgument>()));
          if (ctx.fake case final fake?) {
            expect(nativeCount(fake, 'systemConnectedDevices'), 0, reason: 'before native');
            expect(found.map((d) => d.id), isNot(contains(other)), reason: 'no OBC-CONF');
          }
        } else {
          final all = await central.systemConnectedDevices();
          expect(all.map((d) => d.id), contains(id), reason: 'Android: every connected device');
          if (ctx.fake != null) {
            expect(all.map((d) => d.id), contains(other), reason: 'connected by another app');
          }
        }
      } finally {
        await session.disconnect();
      }
      if (ctx.fake != null) {
        final after = await central.systemConnectedDevices(withServices: [peerService]);
        expect(after.map((d) => d.id), isNot(contains(id)), reason: 'disconnected');
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      await useProfile(fake, FakeProfile.ios18);
      await check();
    }
  },
);
