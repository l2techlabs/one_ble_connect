import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.capabilities.refresh — capabilities are computed once and recomputed each time the
/// adapter reaches poweredOn (B-LC-4).
final Scenario adapterCapabilitiesRefresh = Scenario(
  id: 'adapter.capabilities.refresh',
  rules: const ['B-LC-4'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    int fetches() => fake.calls.where((c) => c.operation == 'getCapabilities').length;

    final before = (await adapter.capabilities()).phy2M;
    expect(before, fake.profile.capability('phy2M'));
    fake.profile = fake.profile.copyWith(capabilities: {'phy2M': !before});
    expect((await adapter.capabilities()).phy2M, before, reason: 'computed once');
    expect(fetches(), 1);

    fake.nativeAdapterState = AdapterState.poweredOff;
    await Future<void>.delayed(Duration.zero);
    expect((await adapter.capabilities()).phy2M, before, reason: 'not refreshed on poweredOff');

    fake.nativeAdapterState = AdapterState.poweredOn;
    await Future<void>.delayed(Duration.zero);
    expect((await adapter.capabilities()).phy2M, !before, reason: 'refreshed on poweredOn');
    expect((await adapter.capabilities()).phy2M, !before);
    expect(fetches(), 2, reason: 'one fetch per poweredOn');
  },
);
