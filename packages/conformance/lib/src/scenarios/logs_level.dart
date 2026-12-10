// TODO(T-204a): use the public BleAdapter.logs / logLevel instead of the core logger, and drop
// this implementation import. Until then the scenario checks the core's log pipeline directly.
// ignore_for_file: implementation_imports

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/logger.dart';

import '../scenario.dart';

/// logs.level — records only at/above the level; off → none (B-LG-1).
final Scenario logsLevel = Scenario(
  id: 'logs.level',
  rules: const ['B-LG-1'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final logger = BleLogger();
    final got = <BleLogLevel>[];
    final sub = logger.records.listen((r) => got.add(r.level));
    final levels = BleLogLevel.values.where((l) => l != BleLogLevel.off);

    Future<List<BleLogLevel>> emitAll(BleLogLevel threshold) async {
      logger.level = threshold;
      got.clear();
      for (final l in BleLogLevel.values) {
        logger.log(l, 'conformance', () => l.name);
      }
      await Future<void>.delayed(Duration.zero); // records are delivered asynchronously
      return [...got];
    }

    expect(await emitAll(BleLogLevel.off), isEmpty, reason: 'off emits nothing');
    // Raising the level step by step on the same listener: only records at and above it.
    for (final threshold in levels) {
      expect(
        await emitAll(threshold),
        levels.where((l) => l.index >= threshold.index),
        reason: 'level ${threshold.name}',
      );
    }
    expect(await emitAll(BleLogLevel.off), isEmpty, reason: 'off again emits nothing');
    await sub.cancel();
  },
);
