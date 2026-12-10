import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';
import 'scan_support.dart' show peerService;
import 'system_support.dart';

/// central.systemConnectionEvents — iOS: connect and disconnect events for the peer, filtered by
/// service and by id; Android without a CDM association: an error event `BleNotSupported`, then
/// close (D-14). Where the capability is false (Android < 31) the error comes before any native
/// call (B-ER-2). F runs Android 34 (native refuses), Android 30 (capability false), then iOS 18,
/// where the peer's OS connection is driven with `systemConnected`; on a device the app's own
/// connect and disconnect drive it.
final Scenario centralSystemConnectionEvents = Scenario(
  id: 'central.systemConnectionEvents',
  rules: const ['B-ER-2'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final id = await peerId(ctx);

    Future<void> notSupported() async {
      final caps = await BleAdapter.instance.capabilities();
      ctx.fake?.clearCalls();
      await expectLater(
        central.systemConnectionEvents(ids: [id]),
        emitsInOrder(<Object>[emitsError(isA<BleNotSupported>()), emitsDone]),
      );
      if (ctx.fake case final fake? when !caps.systemConnectionEvents) {
        expect(nativeCount(fake, 'startSystemConnectionEvents'), 0, reason: 'before native');
      }
    }

    Future<void> events(Stream<SystemConnectionEvent> stream, String filter) async {
      final got = <(DeviceId, bool)>[];
      final starts = switch (ctx.fake) {
        final fake? => nativeCount(fake, 'startSystemConnectionEvents'),
        null => 0,
      };
      final sub = stream.listen((e) {
        if (e.id == id) got.add((e.id, e.connected));
      });
      try {
        if (ctx.fake case final fake?) {
          await pollUntil(
            () => nativeCount(fake, 'startSystemConnectionEvents') > starts,
            reason: 'the native registration',
          );
          final peer = fakePeerOf(fake);
          peer.systemConnected = true;
          await Future<void>.delayed(Duration.zero);
          peer.systemConnected = false;
        } else {
          // No public signal tells when the native registration is in place; the link set-up
          // takes far longer than the registration (checked on the first P run, ios.md §10 #17).
          final session = await central.connect(id);
          await session.disconnect();
        }
        await pollUntil(() => got.length >= 2, reason: 'connect and disconnect by $filter');
        expect(got, [(id, true), (id, false)], reason: 'filtered by $filter');
      } finally {
        await sub.cancel();
      }
    }

    if (!isIos(ctx)) {
      await notSupported();
      if (ctx.fake case final fake?) {
        await useProfile(fake, FakeProfile.android30);
        await notSupported();
        await useProfile(fake, FakeProfile.ios18);
      }
    }
    if (isIos(ctx)) {
      await events(central.systemConnectionEvents(services: [peerService]), 'service');
      await events(central.systemConnectionEvents(ids: [id]), 'id');
    }
  },
);
