import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.address — where `scanFilterAddress` (Android): only the device on that public
/// address; elsewhere (iOS) `scan()` fails with `BleNotSupported` before scanning (B-SC-8, B-ER-2,
/// D-6). The core re-checks the address against the device id (on Android the public address),
/// so OR'd filters stay exact. F runs both branches: the Android profile first, then the iOS one.
/// On F the conformance peer's id is not an address, so F uses an extra virtual device whose id is
/// its address, as on Android.
final Scenario scanFilterAddress = Scenario(
  id: 'scan.filter.address',
  rules: const ['B-SC-8'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    const fAddress = '02:0B:C0:00:00:0A';
    ctx.fake?.addPeripheral(
      VirtualPeripheral(
        id: const DeviceId(fAddress),
        name: 'OBC-ADDR',
        advertisement: const VirtualAdvertisement(
          advertisingData: AdvertiseData(localName: 'OBC-ADDR'),
          address: fAddress,
        ),
      ),
    );
    final address = ctx.fake == null ? peerAddress : fAddress;
    bool atAddress(ScanResult r) => r.deviceId.value.toUpperCase() == address;
    final filters = [ScanFilter(address: address.toLowerCase())];
    Future<void> check() async {
      if ((await BleAdapter.instance.capabilities()).scanFilterAddress) {
        final found = await scanFor(filters: filters);
        expect(found.where(atAddress), isNotEmpty, reason: 'the device at the address is found');
        expectFound(
          ctx,
          found,
          atAddress,
          onF: {const DeviceId(fAddress)},
          reason: 'address (lower case)',
          peerFound: ctx.fake == null,
        );
        // OR with another filter: the address filter still only passes that device.
        final or = await scanFor(
          filters: [
            ...filters,
            const ScanFilter(name: 'Other'),
          ],
        );
        expectFound(
          ctx,
          or,
          (r) => atAddress(r) || r.name == 'Other',
          onF: {const DeviceId(fAddress), decoyOther},
          reason: 'address OR name',
          peerFound: ctx.fake == null,
        );
      } else {
        ctx.fake?.clearCalls();
        await expectLater(
          BleCentral.instance.scan(filters: filters, timeout: scanWindow),
          emitsInOrder(<Object>[emitsError(isA<BleNotSupported>()), emitsDone]),
        );
        if (ctx.fake case final fake?) {
          expect(fake.calls.map((c) => c.operation), isNot(contains('startScan')));
        }
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      expect((await BleAdapter.instance.capabilities()).scanFilterAddress, isTrue);
      // The iOS branch: capabilities are recomputed when the radio comes back on (B-LC-4).
      fake
        ..profile = FakeProfile.ios18
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOn;
      await Future<void>.delayed(Duration.zero);
      expect((await BleAdapter.instance.capabilities()).scanFilterAddress, isFalse);
      await check();
    }
  },
);
