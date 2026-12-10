import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.locationOff — Android 24–30 with location services off → `prepare()` returns
/// `locationServicesOff` (B-AD-6). The `scan()` half (`BlePermissionDenied(['LOCATION_SERVICES'])`)
/// joins with `BleCentral.scan` (T-205a); the core hook it uses is unit-tested in adapter_test.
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
      fake.locationServicesOn = true;
      expect(await adapter.prepare(), BleReadiness.ready, reason: profile.osVersion);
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
  },
);
