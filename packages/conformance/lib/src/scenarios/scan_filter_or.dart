import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.or — two filters are OR'd; the conditions inside one filter are AND'ed (B-SC-3).
final Scenario scanFilterOr = Scenario(
  id: 'scan.filter.or',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    addDecoys(ctx);
    bool named(ScanResult r) => r.name == peerName;
    bool other(ScanResult r) => r.advertisement.manufacturerData.containsKey(0x0059);
    expectFound(
      ctx,
      await scanFor(
        filters: const [
          ScanFilter(name: peerName),
          ScanFilter(manufacturerId: 0x0059),
        ],
      ),
      (r) => named(r) || other(r),
      onF: {fakePeer, decoyOther},
      reason: 'name OR company',
    );
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(name: peerName, manufacturerId: 0x0059)]),
      (r) => named(r) && other(r),
      onF: const {},
      reason: 'name AND company in one filter',
      peerFound: false,
    );
  },
);
