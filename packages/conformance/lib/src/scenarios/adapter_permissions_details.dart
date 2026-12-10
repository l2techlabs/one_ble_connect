import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.permissions.details — `checkPermissions` / `requestPermissions` map the scripted native
/// states to `details` (native names) and `overall`, per role (B-AD-4). `checkPermissions` makes
/// no request and no other OS call (the B-LC-2 "no manager" part is a manual check).
final Scenario adapterPermissionsDetails = Scenario(
  id: 'adapter.permissions.details',
  rules: const ['B-AD-4'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    const peripheral = {BleRole.peripheral};
    const both = {BleRole.central, BleRole.peripheral};

    fake
      ..setPermission(
        'BLUETOOTH_SCAN',
        BlePermissionState.notDetermined,
        afterRequest: BlePermissionState.granted,
      )
      ..setPermission(
        'BLUETOOTH_CONNECT',
        BlePermissionState.denied,
        afterRequest: BlePermissionState.permanentlyDenied,
      );
    final checked = await adapter.checkPermissions();
    expect(checked.overall, BleReadiness.permissionDenied);
    expect(checked.details, {
      'BLUETOOTH_SCAN': BlePermissionState.notDetermined,
      'BLUETOOTH_CONNECT': BlePermissionState.denied,
    });
    expect(() => checked.details['X'] = BlePermissionState.granted, throwsUnsupportedError);
    // Only the check and the core's initialization (none of which prompts or creates a manager).
    expect(
      fake.calls.map((c) => c.operation).toSet(),
      {'initialize', 'checkPermissions', 'setNativeLogLevel', 'getAdapterState'},
      reason: 'checkPermissions shows no UI and makes no other OS call',
    );

    final requested = await adapter.requestPermissions();
    expect(requested.overall, BleReadiness.permissionPermanentlyDenied);
    expect(requested.details, {
      'BLUETOOTH_SCAN': BlePermissionState.granted,
      'BLUETOOTH_CONNECT': BlePermissionState.permanentlyDenied,
    });
    expect((await adapter.checkPermissions()).details, requested.details);

    fake.setPermission('BLUETOOTH_CONNECT', BlePermissionState.granted);
    expect((await adapter.checkPermissions(roles: peripheral)).details.keys, [
      'BLUETOOTH_CONNECT',
      'BLUETOOTH_ADVERTISE',
    ]);
    expect((await adapter.checkPermissions(roles: both)).details.keys, [
      'BLUETOOTH_SCAN',
      'BLUETOOTH_CONNECT',
      'BLUETOOTH_ADVERTISE',
    ]);
    final location = await adapter.requestPermissions(scanForLocation: true);
    expect(location.details.keys, contains('ACCESS_FINE_LOCATION'));
    expect(location.overall, BleReadiness.ready);
    expect(
      (await adapter.checkPermissions()).details.keys,
      contains('ACCESS_FINE_LOCATION'),
      reason: 'checkPermissions follows the last requested scanForLocation',
    );

    fake.profile = FakeProfile.android30;
    expect((await adapter.checkPermissions()).details, {
      'ACCESS_FINE_LOCATION': BlePermissionState.granted,
    });
    fake
      ..profile = FakeProfile.ios18
      ..setPermission('CBManagerAuthorization', BlePermissionState.restricted);
    final ios = await adapter.checkPermissions(roles: both);
    expect(ios.details, {'CBManagerAuthorization': BlePermissionState.restricted});
    expect(ios.overall, BleReadiness.permissionDenied);
  },
);
