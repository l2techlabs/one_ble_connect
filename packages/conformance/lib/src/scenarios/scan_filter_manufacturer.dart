import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.manufacturer — company id; id + data prefix; id + data + mask (B-SC-3).
final Scenario scanFilterManufacturer = Scenario(
  id: 'scan.filter.manufacturer',
  rules: const ['B-SC-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    List<int>? payload(ScanResult r) => r.advertisement.manufacturerData[peerCompany];
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(manufacturerId: peerCompany)]),
      (r) => payload(r) != null,
      onF: {fakePeer, decoyPrefix},
      reason: 'company 0xffff',
    );
    expectFound(
      ctx,
      await scanFor(
        filters: const [
          ScanFilter(manufacturerId: peerCompany, manufacturerData: [0x01, 0x02]),
        ],
      ),
      (r) => startsWith(payload(r), [0x01, 0x02]),
      onF: {fakePeer},
      reason: 'company 0xffff, data 01 02',
    );
    expectFound(
      ctx,
      await scanFor(
        filters: const [
          ScanFilter(manufacturerId: peerCompany, manufacturerData: [0x01]),
        ],
      ),
      (r) => startsWith(payload(r), [0x01]),
      onF: {fakePeer, decoyPrefix},
      reason: 'data is a prefix of the payload',
    );
    expectFound(
      ctx,
      await scanFor(
        filters: const [
          ScanFilter(
            manufacturerId: peerCompany,
            manufacturerData: [0x01, 0x02],
            manufacturerDataMask: [0xff, 0xfc],
          ),
        ],
      ),
      (r) {
        final p = payload(r);
        return p != null && p.length >= 2 && p[0] == 0x01 && p[1] & 0xfc == 0x00;
      },
      onF: {fakePeer, decoyPrefix},
      reason: 'mask ff fc: 01 03 matches 01 02',
    );
    expectFound(
      ctx,
      await scanFor(filters: const [ScanFilter(manufacturerId: 0x0059)]),
      (r) => r.advertisement.manufacturerData.containsKey(0x0059),
      onF: {decoyOther},
      reason: 'company 0x0059',
      peerFound: false,
    );
  },
);
