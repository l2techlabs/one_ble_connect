import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.state.getter — `state` returns the current state without waiting for a change (B-AD-1).
/// Nothing changes the radio while it is awaited, so a getter that waited for a change would never
/// complete (F reports that as "did not complete").
final Scenario adapterStateGetter = Scenario(
  id: 'adapter.state.getter',
  rules: const ['B-AD-1'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    final fake = ctx.fake;
    if (fake == null) {
      expect(await adapter.state, isA<AdapterState>());
      return;
    }
    expect(await adapter.state, AdapterState.poweredOn);
    expect(await adapter.state, AdapterState.poweredOn, reason: 'again, still no change');
    fake.nativeAdapterState = AdapterState.poweredOff;
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.state, AdapterState.poweredOff);
  },
);
