import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.throttle.native — the OS's own `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` (Android scan error 6)
/// ends the scan with `BleScanThrottled` as its only event, then close (B-SC-5). F only: the fake's
/// Android profile is switched to report its throttle as that error (the default is silent), and
/// the core guard is set to a zero window so the 6th start reaches the OS.
final Scenario scanThrottleNative = Scenario(
  id: 'scan.throttle.native',
  rules: const ['B-SC-5'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    fake.profile = fake.profile.copyWith(nativeScanThrottle: FakeScanThrottle.error);
    const off = ScanOptions(throttleGuard: ScanThrottleGuard(window: Duration.zero));
    for (var i = 0; i < 5; i++) {
      await BleCentral.instance
          .scan(options: off, timeout: const Duration(milliseconds: 100))
          .drain<void>();
    }
    final sixth = record(BleCentral.instance.scan(options: off, timeout: scanWindow));
    await sixth.done;
    expect(nativeStarts(fake), hasLength(6), reason: 'the 6th start reached the OS');
    expect(sixth.results, isEmpty);
    expect(sixth.errors, [
      isA<BleScanThrottled>()
          .having((e) => e.nativeCode, 'nativeCode', 6)
          .having((e) => e.retryAfter, 'retryAfter (the OS does not say)', Duration.zero),
    ], reason: 'one error, then close');
    expect(await BleCentral.instance.isScanning.first, isFalse);
  },
);
