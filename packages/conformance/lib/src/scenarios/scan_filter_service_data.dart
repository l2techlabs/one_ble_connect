import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.serviceData — a value is a prefix match on the service data; a null value means
/// presence only (B-SC-3).
final Scenario scanFilterServiceData = Scenario(
  id: 'scan.filter.serviceData',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    List<int>? data(ScanResult r) => r.advertisement.serviceData[peerServiceData];
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(
            serviceData: {
              peerServiceData: const [0xaa, 0xbb],
            },
          ),
        ],
      ),
      (r) => startsWith(data(r), [0xaa, 0xbb]),
      onF: {fakePeer},
      reason: 'value aa bb',
    );
    // A shorter value is a prefix: the peer (aa bb) and the decoy (aa cc) both pass; an exact match
    // would leave both out.
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(
            serviceData: {
              peerServiceData: const [0xaa],
            },
          ),
        ],
      ),
      (r) => startsWith(data(r), [0xaa]),
      onF: {fakePeer, decoyPrefix},
      reason: 'prefix aa',
    );
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(serviceData: {peerServiceData: null}),
        ],
      ),
      (r) => data(r) != null,
      onF: {fakePeer, decoyPrefix},
      reason: 'presence only',
    );
    expectFound(
      ctx,
      await scanFor(
        filters: [
          ScanFilter(serviceData: {BleUuid.short(0xfff9): null}),
        ],
      ),
      (r) => r.advertisement.serviceData.containsKey(BleUuid.short(0xfff9)),
      onF: const {},
      reason: 'a UUID nobody advertises',
      peerFound: false,
    );
  },
);
