import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';
import 'scan_support.dart' show peerService;
import 'system_support.dart';

/// central.systemConnectionEvents.oneFilter — one filter at a time (B-CN-11): two calls with the
/// same filter share one native registration and both get the events; a call with another filter
/// while it is active emits `BleInvalidState`, then closes, without a native call; the last
/// cancel stops native once. F runs the iOS 18 profile (Android needs a CDM association).
final Scenario centralSystemConnectionEventsOneFilter = Scenario(
  id: 'central.systemConnectionEvents.oneFilter',
  rules: const ['B-CN-11'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final central = BleCentral.instance;
    final id = await peerId(ctx);
    await useProfile(fake, FakeProfile.ios18);
    fake.clearCalls();

    final got1 = <bool>[];
    final got2 = <bool>[];
    final sub1 = central.systemConnectionEvents(ids: [id]).listen((e) => got1.add(e.connected));
    final sub2 = central.systemConnectionEvents(ids: [id]).listen((e) => got2.add(e.connected));
    try {
      await pollUntil(
        () => nativeCount(fake, 'startSystemConnectionEvents') == 1,
        reason: 'the shared native registration',
      );
      await expectLater(
        central.systemConnectionEvents(services: [peerService]),
        emitsInOrder(<Object>[emitsError(isA<BleInvalidState>()), emitsDone]),
        reason: 'another filter while one is active',
      );
      expect(nativeCount(fake, 'startSystemConnectionEvents'), 1, reason: 'no native call');

      fakePeerOf(fake).systemConnected = true;
      await pollUntil(() => got1.isNotEmpty && got2.isNotEmpty, reason: 'both calls get it');
      expect(got1, [true]);
      expect(got2, [true]);
    } finally {
      await sub1.cancel();
      expect(nativeCount(fake, 'stopSystemConnectionEvents'), 0, reason: 'one call still listens');
      await sub2.cancel();
    }
    await pollUntil(
      () => nativeCount(fake, 'stopSystemConnectionEvents') == 1,
      reason: 'the last cancel stops native once',
    );
  },
);
