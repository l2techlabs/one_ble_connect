import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.service — only devices advertising the service (B-SC-3). Every listed service must
/// be advertised (AND inside one filter).
final Scenario scanFilterService = Scenario(
  id: 'scan.filter.service',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(services: [peerService]),
        ],
      ),
      (r) => r.advertisement.serviceUuids.contains(peerService),
      onF: {fakePeer},
      reason: 'OBC-CONF service',
    );
    final heartRate = BleUuid.short(0x180d);
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(services: [heartRate]),
        ],
      ),
      (r) => r.advertisement.serviceUuids.contains(heartRate),
      onF: {decoyPrefix, decoyOther},
      reason: '0x180d',
      peerFound: false,
    );
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(services: [peerService, heartRate]),
        ],
      ),
      (r) => false,
      onF: const {},
      reason: 'both services: no device advertises both',
      peerFound: false,
    );
  },
);
