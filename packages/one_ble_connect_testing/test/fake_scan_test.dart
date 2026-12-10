import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'support.dart';

final VirtualAdvertisement rich = VirtualAdvertisement(
  advertisingData: AdvertiseData(
    serviceUuids: [BleUuid.short(0x180d)],
    manufacturerData: const {
      0xffff: [1, 2],
    },
    includeTxPower: true,
  ),
  scanResponse: AdvertiseData(
    localName: 'Adv',
    serviceData: {
      BleUuid.short(0xfff0): const [0xaa],
    },
  ),
  solicitedServiceUuids: [BleUuid.short(0xfff1)],
  txPowerLevel: -8,
  address: 'AA:BB:CC:DD:EE:FF',
  interval: const Duration(milliseconds: 200),
);

/// Runs a scan in fake time for [duration] and returns its events.
List<PlatformScanEvent> scanFor(
  FakeBle fake,
  FakeAsync async,
  Duration duration, {
  int scanId = 1,
  List<PlatformScanFilter> filters = const [],
  PlatformScanSettings? settings,
}) {
  final events = collect(fake.scanEvents);
  final started = track(fake.startScan(scanId, filters, settings ?? scanSettings()));
  async.elapse(duration);
  expect(started().error, isNull);
  return events;
}

void main() {
  tearDown(FakeBle.uninstall);

  test('one report per advertising interval, results in the bridge shape', () {
    fakeAsync((async) {
      final fake = FakeBle.install(now: () => async.getClock(DateTime.utc(2026)).now())
        ..addPeripheral(peripheral(advertisement: rich));
      final events = scanFor(fake, async, const Duration(milliseconds: 450), scanId: 7);
      expect(events, hasLength(3)); // t = 0, 200, 400
      final r = events.first.result!;
      expect(events.first.scanId, 7);
      expect(r.deviceId, 'p1');
      expect(r.name, 'gap-p1');
      expect(r.rssi, -60);
      expect(r.timestampMicros, DateTime.utc(2026).microsecondsSinceEpoch);
      expect(events[1].result!.timestampMicros - r.timestampMicros, 200000);
      expect(r.localName, 'Adv');
      expect(r.serviceUuids, [BleUuid.short(0x180d).value]);
      expect(r.solicitedServiceUuids, [BleUuid.short(0xfff1).value]);
      expect(r.manufacturerData[0xffff], [1, 2]);
      expect(r.serviceData[BleUuid.short(0xfff0).value], [0xaa]);
      expect(r.txPowerLevel, -8);
      expect(r.connectable, isTrue);
      expect(r.primaryPhy, PlatformPhy.le1M);
      expect(r.secondaryPhy, PlatformPhy.none);
      expect(r.rawBytes, [
        ...encodeAdvertisingData(
          serviceUuids: [BleUuid.short(0x180d)],
          manufacturerData: const {
            0xffff: [1, 2],
          },
          txPowerLevel: -8,
        ),
        ...encodeAdvertisingData(
          flags: null,
          localName: 'Adv',
          solicitedServiceUuids: [BleUuid.short(0xfff1)],
          serviceData: {
            BleUuid.short(0xfff0): const [0xaa],
          },
        ),
      ]);
    });
  });

  test('stopScan ends the reports; a new scan uses its own scanId', () {
    fakeAsync((async) {
      final fake = FakeBle.install()..addPeripheral(peripheral());
      final events = scanFor(fake, async, const Duration(milliseconds: 50));
      unawaitedTrack(fake.stopScan());
      async.elapse(const Duration(seconds: 1));
      expect(events, hasLength(1));
      unawaitedTrack(fake.startScan(2, const [], scanSettings()));
      async.elapse(const Duration(milliseconds: 1));
      expect(events.last.scanId, 2);
    });
  });

  test('peripherals added during a scan are reported; advertising false hides them', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final events = scanFor(fake, async, const Duration(milliseconds: 10));
      final p = peripheral();
      fake.addPeripheral(p);
      async.elapse(const Duration(milliseconds: 10));
      expect(events, hasLength(1));
      p.advertising = false;
      async.elapse(const Duration(seconds: 1));
      expect(events, hasLength(1));
      fake.removePeripheral(p.id);
      expect(fake.peripherals, isEmpty);
    });
  });

  test('iOS: no raw bytes, no PHYs, iBeacon withheld, duplicates reported once', () {
    fakeAsync((async) {
      final fake = FakeBle.install(profile: FakeProfile.ios18)
        ..addPeripheral(
          peripheral(
            advertisement: const VirtualAdvertisement(
              advertisingData: AdvertiseData(
                manufacturerData: {
                  0x004c: [0x02, 0x15, 1, 2],
                  0x0001: [9],
                },
              ),
            ),
          ),
        );
      final events = scanFor(
        fake,
        async,
        const Duration(seconds: 1),
        settings: scanSettings(allowDuplicates: false),
      );
      expect(events, hasLength(1));
      final r = events.single.result!;
      expect(r.rawBytes, isNull);
      expect(r.primaryPhy, PlatformPhy.unknown);
      expect(r.manufacturerData.keys, [0x0001]);
    });
  });

  test('iOS without duplicates: reported again when the advertisement changes', () {
    fakeAsync((async) {
      final p = peripheral();
      final fake = FakeBle.install(profile: FakeProfile.ios18)..addPeripheral(p);
      final events = collect(fake.scanEvents);
      track(fake.startScan(1, const [], scanSettings(allowDuplicates: false)));
      async.elapse(const Duration(seconds: 1));
      expect(events, hasLength(1));
      p.advertisement = const VirtualAdvertisement(
        advertisingData: AdvertiseData(localName: 'changed'),
      );
      async.elapse(const Duration(seconds: 1));
      expect(events, hasLength(2), reason: 'ios.md: coalesced until the data changes');
      expect(events.last.result!.localName, 'changed');
    });
  });

  test('Android 24: no connectable flag and no PHYs', () {
    fakeAsync((async) {
      final fake = FakeBle.install(profile: FakeProfile.android24)..addPeripheral(peripheral());
      final r = scanFor(fake, async, const Duration(milliseconds: 1)).single.result!;
      expect(r.connectable, isNull);
      expect(r.primaryPhy, PlatformPhy.unknown);
    });
  });

  test('extended advertisements are not seen by a legacy-only scan', () {
    fakeAsync((async) {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(advertisement: const VirtualAdvertisement(extended: true)));
      expect(
        scanFor(
          fake,
          async,
          const Duration(milliseconds: 1),
          settings: scanSettings(legacyOnly: true),
        ),
        isEmpty,
      );
      expect(scanFor(fake, async, const Duration(milliseconds: 1), scanId: 2), hasLength(1));
    });
  });

  test('Android applies the address filter natively', () {
    fakeAsync((async) {
      final fake = FakeBle.install()..addPeripheral(peripheral(advertisement: rich));
      PlatformScanFilter byAddress(String a) =>
          PlatformScanFilter(serviceUuids: const [], address: a);
      expect(
        scanFor(
          fake,
          async,
          const Duration(milliseconds: 1),
          filters: [byAddress('00:00:00:00:00:01')],
        ),
        isEmpty,
      );
      expect(
        scanFor(
          fake,
          async,
          const Duration(milliseconds: 1),
          scanId: 2,
          filters: [byAddress('AA:BB:CC:DD:EE:FF')],
        ),
        hasLength(1),
      );
    });
  });

  test('location services off: no results where the profile needs them', () {
    fakeAsync((async) {
      final fake = FakeBle.install(profile: FakeProfile.android30)
        ..locationServicesOn = false
        ..addPeripheral(peripheral());
      expect(scanFor(fake, async, const Duration(seconds: 1)), isEmpty);
      fake.locationServicesOn = true;
      expect(scanFor(fake, async, const Duration(milliseconds: 1), scanId: 2), hasLength(1));
    });
  });

  test('native throttle silent (Android default): 6th start in 30 s reports nothing', () {
    fakeAsync((async) {
      final fake = FakeBle.install()..addPeripheral(peripheral());
      for (var i = 1; i <= 5; i++) {
        expect(scanFor(fake, async, const Duration(milliseconds: 1), scanId: i), hasLength(1));
      }
      expect(scanFor(fake, async, const Duration(seconds: 1), scanId: 6), isEmpty);
      async.elapse(const Duration(seconds: 30));
      expect(scanFor(fake, async, const Duration(milliseconds: 1), scanId: 7), hasLength(1));
    });
  });

  test('native throttle error: 6th start fails later with SCAN_FAILED_SCANNING_TOO_FREQUENTLY', () {
    fakeAsync((async) {
      final fake = FakeBle.install(
        profile: FakeProfile.android34.copyWith(nativeScanThrottle: FakeScanThrottle.error),
      );
      for (var i = 1; i <= 5; i++) {
        scanFor(fake, async, const Duration(milliseconds: 1), scanId: i);
      }
      final events = scanFor(fake, async, const Duration(milliseconds: 1), scanId: 6);
      expect(events.single.scanId, 6);
      final e = events.single.error!;
      expect(
        [e.code, e.nativeCode, e.nativeName, e.nativeDomain],
        [PlatformErrorCode.scanThrottled, 6, 'SCAN_FAILED_SCANNING_TOO_FREQUENTLY', 'scan'],
      );
    });
  });

  test('iOS has no native throttle', () {
    fakeAsync((async) {
      final fake = FakeBle.install(profile: FakeProfile.ios17)..addPeripheral(peripheral());
      for (var i = 1; i <= 8; i++) {
        expect(scanFor(fake, async, const Duration(milliseconds: 1), scanId: i), hasLength(1));
      }
    });
  });

  test('failScan: one error event with the scanId and the profile scan domain, then silence', () {
    fakeAsync((async) {
      final fake = FakeBle.install()..addPeripheral(peripheral());
      final events = scanFor(fake, async, const Duration(milliseconds: 50), scanId: 3);
      fake.failScan(kind: FakeErrorKind.unknown, nativeCode: 2);
      async.elapse(const Duration(seconds: 1));
      expect(events, hasLength(2));
      expect(events.last.scanId, 3);
      expect(events.last.error!.nativeDomain, 'scan');
      expect(events.last.error!.nativeCode, 2);
      expect(() => fake.failScan(kind: FakeErrorKind.unknown), throwsStateError);

      fake.profile = FakeProfile.ios18;
      final ios = scanFor(fake, async, const Duration(milliseconds: 1), scanId: 4);
      fake.failScan(kind: FakeErrorKind.poweredOff);
      async.flushMicrotasks();
      expect(ios.last.error!.nativeDomain, 'CBErrorDomain');
    });
  });
}

void unawaitedTrack(Future<void> f) => track(f);
