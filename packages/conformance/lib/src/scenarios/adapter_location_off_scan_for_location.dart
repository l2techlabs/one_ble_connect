import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'adapter_location_off.dart';
import 'scan_support.dart';

/// adapter.locationOff.scanForLocation — Android 31+ with location services off: `prepare()`
/// with `scanForLocation: true` returns `locationServicesOff` and covers ACCESS_FINE_LOCATION;
/// without it, location services do not matter (B-AD-6, D-2). `scan()` follows the
/// `scanForLocation` of the last `prepare()` / `requestPermissions()`: `true` →
/// `BlePermissionDenied(['LOCATION_SERVICES'])`, `false` → it scans.
final Scenario adapterLocationOffScanForLocation = Scenario(
  id: 'adapter.locationOff.scanForLocation',
  rules: const ['B-AD-6'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    for (final profile in [FakeProfile.android31, FakeProfile.android34]) {
      fake
        ..profile = profile
        ..locationServicesOn = false;
      expect(await adapter.prepare(), BleReadiness.ready, reason: '${profile.osVersion}: false');
      expect((await scanFor()).where(isPeer), isNotEmpty, reason: '${profile.osVersion}: false');
      expect(
        await adapter.prepare(scanForLocation: true),
        BleReadiness.locationServicesOff,
        reason: '${profile.osVersion}: true',
      );
      await expectLocationDenied(fake);
      expect(
        (await adapter.requestPermissions(scanForLocation: true)).details,
        containsPair('ACCESS_FINE_LOCATION', BlePermissionState.granted),
      );
      fake.locationServicesOn = true;
      expect(await adapter.prepare(scanForLocation: true), BleReadiness.ready);
      expect((await scanFor()).where(isPeer), isNotEmpty, reason: '${profile.osVersion}: on');
    }
    fake
      ..locationServicesOn = false
      ..setPermission('ACCESS_FINE_LOCATION', BlePermissionState.denied);
    expect(await adapter.prepare(), BleReadiness.ready, reason: 'location not asked for');
    expect(await adapter.prepare(scanForLocation: true), BleReadiness.permissionDenied);
  },
);
