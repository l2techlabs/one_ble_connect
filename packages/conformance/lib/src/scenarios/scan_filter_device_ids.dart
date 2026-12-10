import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.deviceIds — only the listed ids (B-SC-3, D-6). The peer's id is learnt from a
/// first scan, as an app would.
final Scenario scanFilterDeviceIds = Scenario(
  id: 'scan.filter.deviceIds',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    final seen = await scanFor(filters: const [ScanFilter(name: peerName)]);
    expect(seen, isNotEmpty);
    final peer = seen.first.deviceId;
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(deviceIds: [peer]),
        ],
      ),
      (r) => r.deviceId == peer,
      onF: {fakePeer},
      reason: 'the peer id',
    );
    if (ctx.fake != null) {
      expectFound(
        ctx,
        await scanFor(
          filters: const [
            ScanFilter(deviceIds: [fakePeer, decoyOther]),
          ],
        ),
        (r) => r.deviceId == fakePeer || r.deviceId == decoyOther,
        onF: {fakePeer, decoyOther},
        reason: 'two ids',
      );
    }
  },
);
