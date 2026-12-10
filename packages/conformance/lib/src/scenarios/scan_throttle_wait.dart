import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// Five short scans, one after the other (the default guard allows 5 starts per 30 s).
Future<void> fiveScans() async {
  for (var i = 0; i < 5; i++) {
    await BleCentral.instance.scan(timeout: const Duration(milliseconds: 100)).drain<void>();
  }
}

/// Non-F targets: one full guard window (30 s) idle first, so scan starts of earlier scenarios
/// are out of the window and only this scenario's starts count. F starts each scenario fresh.
Future<void> idleThrottleWindow(ScenarioContext ctx) async {
  if (ctx.fake == null) await Future<void>.delayed(const Duration(seconds: 30));
}

/// scan.throttle.wait — Android: the 6th scan start within 30 s waits (default guard `wait`, D-7):
/// the stream stays open and empty, `isScanning` stays `false`, and the native start happens once
/// the first start left the 30 s window; then results arrive (B-SC-5). On F the delay is exact, and
/// the iOS profile (no scan-start limit) is checked too: six starts in a row all run at once.
final Scenario scanThrottleWait = Scenario(
  id: 'scan.throttle.wait',
  rules: const ['B-SC-5'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    await idleThrottleWindow(ctx);
    final t0 = ctx.now();
    await fiveScans();
    final sixth = record(BleCentral.instance.scan());
    DateTime? firstAt;
    sixth.sub.onData((r) {
      firstAt ??= ctx.now();
      sixth.results.add(r);
    });
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(sixth.results, isEmpty, reason: 'waits: no results');
    expect(sixth.errors, isEmpty, reason: 'waits: no error');
    expect(sixth.closed, isFalse, reason: 'waits: the stream stays open');
    expect(await BleCentral.instance.isScanning.first, isFalse, reason: 'not started natively');

    final allowed = t0.add(const Duration(seconds: 30));
    await Future<void>.delayed(allowed.difference(ctx.now()) + const Duration(seconds: 2));
    expect(sixth.results.where(isPeer), isNotEmpty, reason: 'started once allowed');
    expect(firstAt!.isBefore(allowed), isFalse, reason: 'not before the window allowed it');
    expect(sixth.errors, isEmpty);
    await sixth.cancel();

    if (ctx.fake case final fake?) {
      final starts = nativeStarts(fake);
      expect(starts, hasLength(6));
      expect(
        starts[5].at.difference(starts[0].at),
        const Duration(seconds: 30),
        reason: 'F: the 6th start exactly when the 1st left the window',
      );

      // iOS: no guard.
      await switchProfile(fake, FakeProfile.ios18);
      fake.clearCalls();
      final t = ctx.now();
      await fiveScans();
      final found = await scanFor();
      expect(found.where(isPeer), isNotEmpty);
      expect(nativeStarts(fake), hasLength(6));
      expect(nativeStarts(fake).last.at.difference(t), lessThan(const Duration(seconds: 1)));
    }
  },
);
