import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';
import 'scan_throttle_wait.dart';

const ScanOptions _fail = ScanOptions(
  throttleGuard: ScanThrottleGuard(onExceeded: ThrottleAction.fail),
);

/// scan.throttle.fail — Android: the 6th scan start within 30 s with `onExceeded: fail` emits
/// `BleScanThrottled` as its only event and closes, without a native start; `retryAfter` is the
/// time until a start is allowed, and a scan after it runs (B-SC-5). On F `retryAfter` is exact,
/// and the iOS profile (no scan-start limit) is checked too: a 6th start with `fail` runs.
final Scenario scanThrottleFail = Scenario(
  id: 'scan.throttle.fail',
  rules: const ['B-SC-5'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    await idleThrottleWindow(ctx);
    final t0 = ctx.now();
    await fiveScans();
    final sixth = record(BleCentral.instance.scan(options: _fail));
    await sixth.done;
    final at = ctx.now();
    expect(sixth.results, isEmpty);
    expect(sixth.errors, [isA<BleScanThrottled>()], reason: 'one error, then close');
    final retryAfter = (sixth.errors.single as BleScanThrottled).retryAfter;
    expect(retryAfter, greaterThan(Duration.zero));
    expect(
      retryAfter,
      lessThanOrEqualTo(t0.add(const Duration(seconds: 30)).difference(at)),
      reason: 'the first start was made after t0',
    );
    expect(await BleCentral.instance.isScanning.first, isFalse);
    if (ctx.fake case final fake?) {
      final starts = nativeStarts(fake);
      expect(starts, hasLength(5), reason: 'no native start for the throttled scan');
      expect(retryAfter, starts.first.at.add(const Duration(seconds: 30)).difference(at));
    }

    await Future<void>.delayed(retryAfter);
    final again = await scanFor(options: _fail);
    expect(again.where(isPeer), isNotEmpty, reason: 'a scan after retryAfter runs');

    if (ctx.fake case final fake?) {
      // iOS: no guard.
      await switchProfile(fake, FakeProfile.ios18);
      await fiveScans();
      final found = await scanFor(options: _fail);
      expect(found.where(isPeer), isNotEmpty, reason: 'iOS: a 6th start with fail runs');
    }
  },
);
