import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.secondListen — the `scan()` stream is single-subscription: listening twice to the same
/// stream throws `StateError` (the one non-`BleException` the harness allows); the first listener
/// is unaffected (B-SC-2).
final Scenario scanSecondListen = Scenario(
  id: 'scan.secondListen',
  rules: const ['B-SC-2'],
  targets: const {TargetKind.f},
  allowsStateError: true,
  run: (ctx) async {
    final stream = BleCentral.instance.scan(timeout: scanWindow);
    final results = <ScanResult>[];
    final done = Completer<void>();
    final sub = stream.listen(results.add, onDone: done.complete);
    expect(() => stream.listen((_) {}), throwsStateError);
    await done.future;
    await sub.cancel();
    expect(results.where(isPeer), isNotEmpty);
  },
);
