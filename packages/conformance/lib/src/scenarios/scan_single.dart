import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.single — one scan per app: a second `scan()` listened to while one runs emits
/// `BleScanInProgress` as its only event and closes; the first keeps running; after a cancel a new
/// scan starts (B-SC-1, D-18).
final Scenario scanSingle = Scenario(
  id: 'scan.single',
  rules: const ['B-SC-1'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final first = <ScanResult>[];
    // Every report (B-SC-4), so "still running" shows as new results.
    final sub = central.scan(options: const ScanOptions(allowDuplicates: true)).listen(first.add);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(first.where(isPeer), isNotEmpty, reason: 'the first scan runs');

    await expectLater(
      central.scan(),
      emitsInOrder(<Object>[emitsError(isA<BleScanInProgress>()), emitsDone]),
    );

    final before = first.length;
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(first.length, greaterThan(before), reason: 'the first scan is not disturbed');
    await sub.cancel();

    final again = await scanFor();
    expect(again.where(isPeer), isNotEmpty, reason: 'a new scan starts after the cancel');
  },
);
