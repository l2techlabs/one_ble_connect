import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// adapter.locationOff — Android 24–30 with location services off → `prepare()` returns
/// `locationServicesOff` and `scan()` fails with `BlePermissionDenied(['LOCATION_SERVICES'])`
/// before scanning (B-AD-6). With location services on, the scan finds the peer.
final Scenario adapterLocationOff = Scenario(
  id: 'adapter.locationOff',
  rules: const ['B-AD-6'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    for (final profile in [FakeProfile.android24, FakeProfile.android30]) {
      fake
        ..profile = profile
        ..locationServicesOn = false;
      expect(await adapter.prepare(), BleReadiness.locationServicesOff, reason: profile.osVersion);
      expect((await adapter.checkPermissions()).overall, BleReadiness.locationServicesOff);
      expect(
        await adapter.prepare(roles: {BleRole.peripheral}),
        BleReadiness.ready,
        reason: 'only scanning needs location services',
      );
      await expectLocationDenied(fake);
      fake.locationServicesOn = true;
      expect(await adapter.prepare(), BleReadiness.ready, reason: profile.osVersion);
      expect((await scanFor()).where(isPeer), isNotEmpty, reason: profile.osVersion);
    }
    // A missing permission is reported before location services.
    fake
      ..locationServicesOn = false
      ..setPermission('ACCESS_FINE_LOCATION', BlePermissionState.denied);
    expect(await adapter.prepare(), BleReadiness.permissionDenied);
    // The radio is reported before location services.
    fake
      ..setPermission('ACCESS_FINE_LOCATION', BlePermissionState.granted)
      ..nativeAdapterState = AdapterState.poweredOff;
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.prepare(), BleReadiness.poweredOff);
    // iOS has no location-services rule.
    fake
      ..profile = FakeProfile.ios18
      ..nativeAdapterState = AdapterState.poweredOn;
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.prepare(), BleReadiness.ready);
    expect((await scanFor()).where(isPeer), isNotEmpty, reason: 'iOS scans with location off');
  },
);

/// `scan()` emits `BlePermissionDenied(['LOCATION_SERVICES'])` and closes; no native scan starts.
Future<void> expectLocationDenied(FakeBle fake) async {
  fake.clearCalls();
  await expectLater(
    BleCentral.instance.scan(),
    emitsInOrder(<Object>[
      emitsError(
        isA<BlePermissionDenied>().having((e) => e.permissions, 'permissions', [
          'LOCATION_SERVICES',
        ]),
      ),
      emitsDone,
    ]),
  );
  expect(fake.calls.map((c) => c.operation), isNot(contains('startScan')));
}
