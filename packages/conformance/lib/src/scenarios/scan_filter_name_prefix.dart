import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.namePrefix — names starting with the prefix (B-SC-3).
final Scenario scanFilterNamePrefix = Scenario(
  id: 'scan.filter.namePrefix',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(namePrefix: 'OBC-')]),
      (r) => r.name?.startsWith('OBC-') ?? false,
      onF: {fakePeer, decoyPrefix},
      reason: 'prefix OBC-',
    );
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(namePrefix: 'OBC-CONF-')]),
      (r) => r.name?.startsWith('OBC-CONF-') ?? false,
      onF: {decoyPrefix},
      reason: 'prefix OBC-CONF-',
      peerFound: false,
    );
  },
);
