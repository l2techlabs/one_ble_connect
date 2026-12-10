import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.prepare.misconfigured — a missing permission / Info.plist key / target SDK < 31:
/// `prepare()` returns `misconfigured` and every other entry point throws `BleMisconfigured`
/// with the fix (B-AD-4), `checkPermissions` / `requestPermissions` included. The check runs
/// before any OS call: the fake sees only `initialize` and `checkPermissions`.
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

    await expectLater(adapter.checkPermissions(), misconfigured);
    await expectLater(adapter.requestPermissions(), misconfigured);
    await expectLater(adapter.requestEnable(), misconfigured);
    await expectLater(adapter.openSettings(), misconfigured);
    await expectLater(adapter.openSettings(page: BleSettingsPage.app), misconfigured);
    await expectLater(adapter.capabilities(), misconfigured);
    await expectLater(adapter.state, misconfigured);
    await expectLater(adapter.states.first, misconfigured);

    expect(fake.calls.map((c) => c.operation).toSet(), {
      'initialize',
      'checkPermissions',
    }, reason: 'no OS call beyond the permission check');

    // A misconfiguration reported after a successful start (e.g. the peripheral role without
    // BLUETOOTH_ADVERTISE) also throws from check/requestPermissions and makes prepare() return
    // misconfigured — the guard is not only an init-time check.
    fake.misconfiguration = null;
    expect(await adapter.prepare(), isNot(BleReadiness.misconfigured));
    const late = 'Declare BLUETOOTH_ADVERTISE in AndroidManifest.xml';
    fake.misconfiguration = late;
    final lateMisconfigured = throwsA(isA<BleMisconfigured>().having((e) => e.fix, 'fix', late));
    await expectLater(adapter.checkPermissions(roles: {BleRole.peripheral}), lateMisconfigured);
    await expectLater(adapter.requestPermissions(roles: {BleRole.peripheral}), lateMisconfigured);
    expect(await adapter.prepare(roles: {BleRole.peripheral}), BleReadiness.misconfigured);
  },
);
