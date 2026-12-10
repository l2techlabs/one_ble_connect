import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// logs.level — records only at/above the level; off → none (B-LG-1).
///
/// The same activity runs at every level. At `trace` it gives the baseline; at each higher level
/// the set of levels seen must equal the baseline's levels at or above it (compared as sets of
/// levels, not record by record; F, where the activity is
/// deterministic: forwarded native trace records, debug call records, info state changes and a
/// warning for a failed call). E/P check that nothing below the level appears.
final Scenario logsLevel = Scenario(
  id: 'logs.level',
  rules: const ['B-LG-1'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    final fake = ctx.fake;
    final previous = adapter.logLevel;
    final got = <BleLogLevel>[];
    final sub = adapter.logs.listen((r) => got.add(r.level));

    Future<void> activity() async {
      if (fake == null) {
        await adapter.state;
        await adapter.capabilities();
        return;
      }
      fake
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOn;
      await adapter.openSettings();
      fake.failNext('openSettings', kind: FakeErrorKind.unknown);
      await expectLater(adapter.openSettings(), throwsA(isA<BleUnknownError>()));
    }

    Future<Set<BleLogLevel>> at(BleLogLevel threshold) async {
      adapter.logLevel = threshold;
      expect(adapter.logLevel, threshold);
      await Future<void>.delayed(Duration.zero);
      got.clear();
      await activity();
      await Future<void>.delayed(Duration.zero); // records are delivered asynchronously
      final seen = got.toSet();
      expect(
        seen.where((l) => l.index < threshold.index),
        isEmpty,
        reason: 'level ${threshold.name}: $got',
      );
      return seen;
    }

    // Leave the target as found, also when a check fails (E/P keep their level).
    try {
      if (fake != null) expect(previous, BleLogLevel.warning, reason: 'default after install');
      expect(await at(BleLogLevel.off), isEmpty, reason: 'off emits nothing');
      final baseline = await at(BleLogLevel.trace);
      if (fake != null) {
        expect(
          baseline,
          containsAll(<BleLogLevel>[
            BleLogLevel.trace,
            BleLogLevel.debug,
            BleLogLevel.info,
            BleLogLevel.warning,
          ]),
          reason: 'the F activity covers four levels',
        );
      }
      // Raising the level step by step on the same listener: only records at and above it.
      for (final threshold in [
        BleLogLevel.debug,
        BleLogLevel.info,
        BleLogLevel.warning,
        BleLogLevel.error,
      ]) {
        final seen = await at(threshold);
        if (fake != null) {
          expect(
            seen,
            baseline.where((l) => l.index >= threshold.index).toSet(),
            reason: 'level ${threshold.name}',
          );
        }
      }
      expect(await at(BleLogLevel.off), isEmpty, reason: 'off again emits nothing');
    } finally {
      await sub.cancel();
      adapter.logLevel = previous;
    }
  },
);
