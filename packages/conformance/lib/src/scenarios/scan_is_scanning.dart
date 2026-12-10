import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// scan.isScanning — `isScanning` emits the current value first to each listener, then changes
/// without repeats: `true` when a scan starts, `false` after a cancel and after a timeout
/// (B-SC-1, B-SC-2; api.md §0 rule 3).
final Scenario scanIsScanning = Scenario(
  id: 'scan.isScanning',
  rules: const ['B-SC-1', 'B-SC-2'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 200));
    final values = <bool>[];
    final sub = central.isScanning.listen(values.add);
    await settle();
    expect(values, [false], reason: 'current value first');

    final scan = central.scan().listen((_) {});
    await settle();
    expect(values, [false, true], reason: 'true when the scan starts');
    expect(await central.isScanning.first, isTrue, reason: 'a new listener gets true first');

    await scan.cancel();
    await settle();
    expect(values, [false, true, false], reason: 'false after cancel');

    await central.scan(timeout: const Duration(milliseconds: 500)).drain<void>();
    await settle();
    expect(values, [false, true, false, true, false], reason: 'false after the timeout');
    await sub.cancel();
  },
);
