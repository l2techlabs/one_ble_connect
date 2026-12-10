import 'dart:async';

import 'package:conformance/conformance.dart';
import 'package:fake_async/fake_async.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';
// The fake's scan-throttle windows, for the pending-timer check (not exported by the package).
// ignore: implementation_imports
import 'package:one_ble_connect_testing/src/fake.dart' show scanThrottleTimers;

/// The F target (conformance.md "F fixture"): a fresh [FakeBle] with the conformance peer, on
/// fake time. Lives under test/ because fake_async is a dev dependency.
///
/// harness.cleanup on F adds what only F can see to the runner's public-API checks (`isScanning`,
/// runner.dart): no peripheral still connected (open sessions) and no pending timer (a running
/// scan reports on a timer, as do scripted latencies, delays and core timeouts). The fake's native
/// scan-throttle windows (one 30 s timer per scan start, the OS's memory of recent starts) are
/// not counted.
final class FTarget implements ConformanceTarget {
  /// F with [profile] (default android34). [expectedCapabilities] replaces the recorded
  /// expectations, which on F are the profile's own values.
  FTarget({FakeProfile? profile, Map<String, bool>? expectedCapabilities, this.maxSteps = 100000})
    : profile = profile ?? FakeProfile.android34,
      _expected = expectedCapabilities;

  /// The capability profile the fake runs with.
  final FakeProfile profile;
  final Map<String, bool>? _expected;

  /// Fake time a scenario may take before it counts as stuck.
  static const Duration limit = Duration(days: 1);

  /// Timer steps a scenario may take before it counts as stuck (e.g. a fast periodic timer that
  /// keeps a body that never finishes alive).
  final int maxSteps;

  @override
  TargetKind get kind => TargetKind.f;

  @override
  bool? expectedCapability(String name) {
    final expected = _expected;
    return expected == null ? profile.capability(name)! as bool : expected[name];
  }

  @override
  Future<bool> reportedCapability(String name) async => profile.capability(name)! as bool;

  @override
  Future<TargetRun> execute(Future<void> Function(ScenarioContext ctx) body) async {
    final async = FakeAsync();
    // Start and period of every timer the scenario zone creates, so time advances timer by timer
    // and stops as soon as the body finishes: a leftover timer stays pending.
    final timers = <Timer, (Duration, Duration)>{};
    Timer track(Timer t, Duration d) {
      timers[t] = (async.elapsed, d);
      return t;
    }

    final uncaught = <Object>[];
    late final FakeBle fake;
    Object? error;
    var done = false;
    async.run(
      (_) => runZonedGuarded(
        () {
          final now = async.getClock(DateTime(2026)).now;
          fake = FakeBle.install(profile: profile, now: now);
          fake.addPeripheral(VirtualPeripheral.conformancePeer());
          unawaited(
            body(ScenarioContext(target: kind, fake: fake, now: now)).then<void>(
              (_) => done = true,
              onError: (Object e) {
                error = e;
                done = true;
              },
            ),
          );
        },
        (e, _) => uncaught.add(e),
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, d, f) => track(parent.createTimer(zone, d, f), d),
          createPeriodicTimer: (_, parent, zone, d, f) =>
              track(parent.createPeriodicTimer(zone, d, f), d),
        ),
      ),
    );
    for (var step = 0; step < maxSteps; step++) {
      async.flushMicrotasks();
      // Some futures complete on the real microtask queue (e.g. StreamSubscription.cancel's), so
      // give the real event loop a turn before deciding the body waits on a fake timer.
      await Future<void>.delayed(Duration.zero);
      if (done) break;
      if (async.microtaskCount > 0) continue;
      Duration? next;
      timers.forEach((t, v) {
        final due = v.$1 + v.$2 * (t.tick + 1);
        if (t.isActive && (next == null || due < next!)) next = due;
      });
      final at = next;
      if (at == null || at > limit) break; // nothing left that could finish the body
      async.elapse(at > async.elapsed ? at - async.elapsed : Duration.zero);
    }
    async.flushMicrotasks();
    final windows = scanThrottleTimers(fake);
    final cleanup = [
      for (final p in fake.peripherals)
        if (p.connected) 'session to ${p.id.value} still open',
      for (final t in async.pendingTimers)
        if (!windows.contains(t))
          'timer still pending (duration ${t.duration}, periodic: ${t.isPeriodic})',
    ];
    async.run((_) => FakeBle.uninstall());
    async.flushMicrotasks();
    return TargetRun(error: error, uncaught: uncaught, cleanup: cleanup, completed: done);
  }
}
