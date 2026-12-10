import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.state.initial — `states` emits the current state first to each listener, then
/// changes, de-duplicated (B-AD-1).
final Scenario adapterStateInitial = Scenario(
  id: 'adapter.state.initial',
  rules: const ['B-AD-1'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    final first = <AdapterState>[];
    final sub1 = adapter.states.listen(first.add);
    await Future<void>.delayed(Duration.zero);
    final current = await adapter.state;
    expect(first, [current], reason: 'first listener gets the current state first');

    final fake = ctx.fake;
    if (fake != null) {
      fake.nativeAdapterState = AdapterState.poweredOff;
      await Future<void>.delayed(Duration.zero);
      // A second listener, after a change: its first event is the state now, not the old one.
      final second = <AdapterState>[];
      final sub2 = adapter.states.listen(second.add);
      await Future<void>.delayed(Duration.zero);
      fake
        ..nativeAdapterState = AdapterState.turningOn
        ..nativeAdapterState = AdapterState.poweredOn;
      await Future<void>.delayed(Duration.zero);
      expect(first, [
        current,
        AdapterState.poweredOff,
        AdapterState.turningOn,
        AdapterState.poweredOn,
      ]);
      expect(second, [AdapterState.poweredOff, AdapterState.turningOn, AdapterState.poweredOn]);
      await sub2.cancel();
    }
    for (var i = 1; i < first.length; i++) {
      expect(first[i], isNot(first[i - 1]), reason: 'de-duplicated: $first');
    }
    await sub1.cancel();
  },
);
