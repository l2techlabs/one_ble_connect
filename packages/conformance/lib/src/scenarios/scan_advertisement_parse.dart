import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.advertisement.parse — every `ScanResult` / `Advertisement` field of the peer's legacy
/// advertisement (docs/spec/obc-conf.md): name, service and solicited UUIDs, manufacturer and
/// service data, tx power, connectable; `rssi` in −127..+20; `timestamp` within the test window and
/// non-decreasing; `rawBytes` equals the air bytes where `rawAdvertisementBytes`, else null; PHYs.
/// F runs the Android profile (PHYs reported), then the iOS one (no PHYs).
final Scenario scanAdvertisementParse = Scenario(
  id: 'scan.advertisement.parse',
  rules: const [],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    Future<void> check() async {
      final caps = await BleAdapter.instance.capabilities();
      final start = ctx.now();
      final results = (await scanFor()).where(isPeer).toList();
      final end = ctx.now();
      expect(results, isNotEmpty);
      DateTime? last;
      for (final r in results) {
        final a = r.advertisement;
        expect(r.name, peerName);
        expect(a.localName, peerName);
        expect(a.serviceUuids, contains(peerService));
        expect(a.solicitedServiceUuids, contains(BleUuid.short(0xfff1)));
        expect(a.manufacturerData.keys, contains(peerCompany));
        expect(a.manufacturerData[peerCompany], [0x01, 0x02]);
        expect(a.serviceData[peerServiceData], [0xaa, 0xbb]);
        expect(a.txPowerLevel, 0);
        expect(a.connectable, anyOf(isNull, isTrue), reason: 'null where not reported');
        expect(r.rssi, inInclusiveRange(-127, 20));
        expect(r.timestamp.isBefore(start), isFalse, reason: 'timestamp in the test window');
        expect(r.timestamp.isAfter(end), isFalse, reason: 'timestamp in the test window');
        if (last != null) expect(r.timestamp.isBefore(last), isFalse, reason: 'non-decreasing');
        last = r.timestamp;
        // Legacy advertising: primary LE 1M and no secondary PHY (`none`, api.md
        // AdvertisementPhy). Where the platform reports no PHYs at all (iOS, Android < 26) both
        // are `unknown`.
        if (a.primaryPhy == AdvertisementPhy.unknown) {
          expect(a.secondaryPhy, AdvertisementPhy.unknown, reason: 'no PHYs reported');
        } else {
          expect(a.primaryPhy, AdvertisementPhy.le1M);
          expect(a.secondaryPhy, AdvertisementPhy.none);
        }
        if (caps.rawAdvertisementBytes) {
          expect(a.rawBytes, _airBytes());
        } else {
          expect(a.rawBytes, isNull);
        }
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      expect((await BleAdapter.instance.capabilities()).rawAdvertisementBytes, isTrue);
      fake
        ..profile = FakeProfile.ios18
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOn;
      await Future<void>.delayed(Duration.zero);
      expect((await BleAdapter.instance.capabilities()).rawAdvertisementBytes, isFalse);
      await check();
    }
  },
);

/// Advertising data (flags 06, service, manufacturer data, tx power) then the scan response
/// (solicited 0xfff1, service data, local name), as the peer sends them.
List<int> _airBytes() => [
  ...encodeAdvertisingData(
    serviceUuids: [peerService],
    manufacturerData: const {
      peerCompany: [0x01, 0x02],
    },
    txPowerLevel: 0,
  ),
  ...encodeAdvertisingData(
    flags: null,
    localName: peerName,
    solicitedServiceUuids: [BleUuid.short(0xfff1)],
    serviceData: {
      peerServiceData: const [0xaa, 0xbb],
    },
  ),
];
