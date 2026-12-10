import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.name — exact name only: `OBC-CONF` matches the peer, not `OBC-CONF-2` (B-SC-3).
final Scenario scanFilterName = Scenario(
  id: 'scan.filter.name',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(name: peerName)]),
      (r) => r.name == peerName,
      onF: {fakePeer},
      reason: 'name OBC-CONF',
    );
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(name: 'OBC')]),
      (r) => r.name == 'OBC',
      onF: const {},
      reason: 'a prefix is not an exact name',
      peerFound: false,
    );
  },
);
