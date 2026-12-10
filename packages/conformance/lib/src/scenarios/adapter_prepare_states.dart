import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.prepare.states — scripted permission and radio states map to `permissionDenied`,
/// `permissionPermanentlyDenied`, `poweredOff` and `unsupported`; `prepare()` never throws for
/// them (B-AD-4). A permanently denied permission is not requested again (no dialog can show).
final Scenario adapterPrepareStates = Scenario(
  id: 'adapter.prepare.states',
  rules: const ['B-AD-4'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    int requests() => fake.calls.where((c) => c.operation == 'requestPermissions').length;

    // Permissions (Android 34).
    fake.setPermission('BLUETOOTH_SCAN', BlePermissionState.denied);
    expect(await adapter.prepare(), BleReadiness.permissionDenied, reason: 'denied again');
    expect(requests(), 1);

    fake.setPermission(
      'BLUETOOTH_SCAN',
      BlePermissionState.notDetermined,
      afterRequest: BlePermissionState.permanentlyDenied,
    );
    expect(await adapter.prepare(), BleReadiness.permissionPermanentlyDenied);
    expect(requests(), 2);

    fake.setPermission('BLUETOOTH_SCAN', BlePermissionState.permanentlyDenied);
    expect(await adapter.prepare(), BleReadiness.permissionPermanentlyDenied);
    expect(requests(), 2, reason: 'permanently denied: not requested');

    fake
      ..setPermission('BLUETOOTH_ADVERTISE', BlePermissionState.denied)
      ..setPermission('BLUETOOTH_SCAN', BlePermissionState.granted);
    expect(await adapter.prepare(), BleReadiness.ready, reason: 'advertise not needed');
    expect(await adapter.prepare(roles: {BleRole.peripheral}), BleReadiness.permissionDenied);
    fake.setPermission('BLUETOOTH_ADVERTISE', BlePermissionState.granted);

    // Radio.
    for (final (state, expected) in [
      (AdapterState.poweredOff, BleReadiness.poweredOff),
      (AdapterState.turningOff, BleReadiness.poweredOff),
      (AdapterState.turningOn, BleReadiness.poweredOff),
      (AdapterState.unsupported, BleReadiness.unsupported),
      (AdapterState.unauthorized, BleReadiness.permissionDenied),
      (AdapterState.unknown, BleReadiness.poweredOff), // after the 2 s wait (B-AD-2)
      (AdapterState.poweredOn, BleReadiness.ready),
    ]) {
      fake.nativeAdapterState = state;
      await Future<void>.delayed(Duration.zero);
      expect(await adapter.prepare(), expected, reason: state.name);
    }

    // Permissions are reported before the radio.
    fake
      ..nativeAdapterState = AdapterState.poweredOff
      ..setPermission('BLUETOOTH_CONNECT', BlePermissionState.denied);
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.prepare(), BleReadiness.permissionDenied);

    // iOS: denied and restricted.
    fake
      ..profile = FakeProfile.ios18
      ..nativeAdapterState = AdapterState.poweredOn;
    for (final s in [BlePermissionState.denied, BlePermissionState.restricted]) {
      fake.setPermission('CBManagerAuthorization', s);
      await Future<void>.delayed(Duration.zero);
      expect(await adapter.prepare(), BleReadiness.permissionDenied, reason: 'iOS ${s.name}');
    }
  },
);
