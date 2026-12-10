import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.options — `discover: false` → `connect` completes after the link without a discovery;
/// `requestMtu: false` → no MTU request (B-CN-2). F checks the native calls.
///
/// Not yet: `gatt` is `null` and a later `discover()` works (T-208a); Android `mtu` stays 23, iOS
/// `mtu` per its formula (T-212a). They join this scenario, on every target, with those tasks.
final Scenario connectOptions = Scenario(
  id: 'connect.options',
  rules: const ['B-CN-2'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final id = await peerId(ctx);
    final fake = ctx.fake;
    final central = BleCentral.instance;

    final noDiscovery = await central.connect(id, options: const ConnectOptions(discover: false));
    expect(noDiscovery.state, SessionState.connected);
    await noDiscovery.disconnect();
    if (fake != null) {
      expect(nativeCount(fake, 'discoverServices'), 0, reason: 'discover: false');
      expect(nativeCount(fake, 'requestMtu'), 1);
      fake.clearCalls();
    }

    final noMtu = await central.connect(id, options: const ConnectOptions(requestMtu: false));
    expect(noMtu.state, SessionState.connected);
    await noMtu.disconnect();
    if (fake != null) {
      expect(nativeCount(fake, 'requestMtu'), 0, reason: 'requestMtu: false');
      expect(nativeCount(fake, 'discoverServices'), 1);
    }
  },
);
