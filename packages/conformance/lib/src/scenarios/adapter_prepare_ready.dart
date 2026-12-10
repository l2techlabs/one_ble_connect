import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.prepare.ready — permissions granted and the radio on → `ready` (B-AD-4). On F also:
/// not granted yet → `prepare()` requests, then `ready`; already granted → no request.
/// On E/P the bench grants the permissions beforehand.
final Scenario adapterPrepareReady = Scenario(
  id: 'adapter.prepare.ready',
  rules: const ['B-AD-4'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    expect(await adapter.prepare(), BleReadiness.ready);
    final fake = ctx.fake;
    if (fake == null) return;
    int requests() => fake.calls.where((c) => c.operation == 'requestPermissions').length;

    expect(requests(), 0, reason: 'everything granted: no request');
    expect(await adapter.prepare(roles: {BleRole.central, BleRole.peripheral}), BleReadiness.ready);

    fake
      ..setPermission(
        'BLUETOOTH_SCAN',
        BlePermissionState.notDetermined,
        afterRequest: BlePermissionState.granted,
      )
      ..setPermission(
        'BLUETOOTH_CONNECT',
        BlePermissionState.denied,
        afterRequest: BlePermissionState.granted,
      );
    expect(await adapter.prepare(), BleReadiness.ready);
    expect(requests(), 1);

    for (final profile in [FakeProfile.android24, FakeProfile.android30, FakeProfile.ios18]) {
      fake.profile = profile;
      expect(await adapter.prepare(), BleReadiness.ready, reason: profile.osVersion);
    }
    fake
      ..profile = FakeProfile.ios13
      ..setPermission(
        'CBManagerAuthorization',
        BlePermissionState.notDetermined,
        afterRequest: BlePermissionState.granted,
      );
    expect(await adapter.prepare(), BleReadiness.ready, reason: 'iOS: first prompt accepted');
    expect(requests(), 2);
  },
);
