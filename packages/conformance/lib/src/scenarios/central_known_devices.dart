import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// central.knownDevices — after the peer was seen, `knownDevices([peer, unknownId])` returns only
/// the peer, without scanning (`isScanning` stays `false`).
final Scenario centralKnownDevices = Scenario(
  id: 'central.knownDevices',
  rules: const [],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final id = await peerId(ctx); // off F a scan: the peer was seen
    // Ids no OS knows: an iOS-style UUID and an Android address never seen.
    const unknown = DeviceId('00000000-0000-4000-8000-0000000000ff');
    const unknownAddress = DeviceId('02:0B:C0:00:00:FF');
    final scanning = <bool>[];
    final sub = central.isScanning.listen(scanning.add);
    try {
      ctx.fake?.clearCalls();
      final known = await central.knownDevices([id, unknown, unknownAddress]);
      expect(known.map((d) => d.id), [id], reason: 'only the peer');
      await Future<void>.delayed(Duration.zero);
      expect(scanning, everyElement(isFalse), reason: 'no scan starts');
      if (ctx.fake case final fake?) {
        expect(nativeCount(fake, 'startScan'), 0, reason: 'no native scan');
        expect(known.single.name, 'OBC-CONF', reason: 'the OS-cached name');
      }
    } finally {
      await sub.cancel();
    }
  },
);
