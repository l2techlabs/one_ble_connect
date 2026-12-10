import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.state.iosResetting — iOS native `resetting` → `unknown` (B-AD-1). The bridge has no
/// `resetting`: the iOS plugin sends `unknown`, which the fake reproduces.
final Scenario adapterStateIosResetting = Scenario(
  id: 'adapter.state.iosResetting',
  rules: const ['B-AD-1'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!..profile = FakeProfile.ios18;
    final adapter = BleAdapter.instance;
    final got = <AdapterState>[];
    final sub = adapter.states.listen(got.add);
    await Future<void>.delayed(Duration.zero);
    fake.simulateIosResetting(after: const Duration(milliseconds: 100));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await adapter.state, AdapterState.unknown, reason: 'while resetting');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got, [AdapterState.poweredOn, AdapterState.unknown, AdapterState.poweredOn]);
    await sub.cancel();
  },
);
