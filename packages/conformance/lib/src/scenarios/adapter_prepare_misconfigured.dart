import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.prepare.misconfigured — a missing permission / Info.plist key / target SDK < 31:
/// `prepare()` returns `misconfigured` and every other entry point throws `BleMisconfigured`
/// with the fix (B-AD-4). `checkPermissions` / `requestPermissions` report it as `overall`. The
/// check runs before any OS call: the fake sees only `initialize` and the permission calls.
final Scenario adapterPrepareMisconfigured = Scenario(
  id: 'adapter.prepare.misconfigured',
  rules: const ['B-AD-4'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    const fix = 'Add NSBluetoothAlwaysUsageDescription to Info.plist';
    fake.misconfiguration = fix;
    final adapter = BleAdapter.instance;
    final misconfigured = throwsA(isA<BleMisconfigured>().having((e) => e.fix, 'fix', fix));

    expect(await adapter.prepare(), BleReadiness.misconfigured);
    expect(await adapter.prepare(roles: {BleRole.peripheral}), BleReadiness.misconfigured);
    expect(
      await adapter.prepare(roles: {BleRole.central, BleRole.peripheral}, scanForLocation: true),
      BleReadiness.misconfigured,
    );
    expect((await adapter.checkPermissions()).overall, BleReadiness.misconfigured);
    expect((await adapter.requestPermissions()).overall, BleReadiness.misconfigured);

    await expectLater(adapter.requestEnable(), misconfigured);
    await expectLater(adapter.openSettings(), misconfigured);
    await expectLater(adapter.openSettings(page: BleSettingsPage.app), misconfigured);
    await expectLater(adapter.capabilities(), misconfigured);
    await expectLater(adapter.state, misconfigured);
    await expectLater(adapter.states.first, misconfigured);

    expect(
      fake.calls.map((c) => c.operation).toSet(),
      {'initialize', 'checkPermissions', 'requestPermissions'},
      reason: 'no OS call beyond the permission check (and the explicit request)',
    );
  },
);
