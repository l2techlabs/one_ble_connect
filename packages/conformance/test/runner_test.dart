// Self-tests of the conformance runner: selection, reporting, the harness assertions
// (errors.noLeak, harness.cleanup) and the capability-gated (⚑) rule, all on the F target.
import 'dart:async';

import 'package:conformance/conformance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'f_target.dart';

Scenario _scenario(
  String id,
  Future<void> Function(ScenarioContext ctx) run, {
  Set<TargetKind> targets = const {TargetKind.f},
  List<String> capabilities = const [],
  bool allowsStateError = false,
}) => Scenario(
  id: id,
  rules: const [],
  targets: targets,
  capabilities: capabilities,
  allowsStateError: allowsStateError,
  run: run,
);

Future<void> _ok(ScenarioContext ctx) async {}

Future<ScenarioResult> _runOne(Scenario s, {FTarget? target}) async {
  final report = await runConformance(target ?? FTarget(), scenarios: [s]);
  expect(report.results, hasLength(1));
  return report.results.single;
}

Matcher _failed(String reason) => isA<ScenarioResult>()
    .having((r) => r.outcome, 'outcome', Outcome.fail)
    .having((r) => r.reasons.join('\n'), 'reasons', contains(reason));

void main() {
  group('selection and report', () {
    final all = [
      _scenario('self.a', _ok),
      _scenario('self.a.deep', _ok),
      _scenario('self.ab', _ok),
      _scenario('other.b', _ok),
      _scenario('self.deviceOnly', _ok, targets: const {TargetKind.e, TargetKind.p}),
    ];

    Future<List<String>> ids(String select) async => (await runConformance(
      FTarget(),
      select: select,
      scenarios: all,
    )).results.map((r) => r.id).toList();

    test('an exact id selects that scenario and the ones below it', () async {
      expect(await ids('self.a'), ['self.a', 'self.a.deep']);
    });

    test('a prefix selects whole id segments only', () async {
      expect(await ids('self'), ['self.a', 'self.a.deep', 'self.ab']);
    });

    test('no selection runs every scenario for the target', () async {
      final report = await runConformance(FTarget(), scenarios: all);
      expect(report.results.map((r) => r.id), ['self.a', 'self.a.deep', 'self.ab', 'other.b']);
    });

    test('a selection that matches nothing on the target is an error', () async {
      await expectLater(
        runConformance(FTarget(), select: 'self.deviceOnly', scenarios: all),
        throwsArgumentError,
      );
      await expectLater(
        runConformance(FTarget(), select: 'nope', scenarios: all),
        throwsArgumentError,
      );
    });

    test('a clean scenario passes and the report says so', () async {
      final report = await runConformance(FTarget(), scenarios: [_scenario('self.ok', _ok)]);
      expect(report.passed, isTrue);
      expect(report.results.single.outcome, Outcome.pass);
      expect(report.toString(), contains('PASS self.ok'));
    });

    test('a failed assertion fails the scenario and the run', () async {
      final report = await runConformance(
        FTarget(),
        scenarios: [_scenario('self.ok', _ok), _scenario('self.bad', (ctx) async => expect(1, 2))],
      );
      expect(report.passed, isFalse);
      expect(report.results.last, _failed('assertion'));
      expect(report.toString(), contains('FAIL self.bad'));
    });

    test('a scenario that never completes fails instead of hanging', () async {
      final r = await _runOne(_scenario('self.hang', (ctx) => Completer<void>().future));
      expect(r, _failed('did not complete'));
    });

    test('a body kept alive by a fast timer fails after the step cap', () async {
      final r = await _runOne(
        _scenario('self.spin', (ctx) async {
          final t = Timer.periodic(const Duration(milliseconds: 1), (_) {});
          await Completer<void>().future;
          t.cancel();
        }),
        target: FTarget(maxSteps: 50),
      );
      expect(r, _failed('did not complete'));
      expect(
        r,
        _failed('harness.cleanup: timer still pending (duration 0:00:00.001000, periodic: true)'),
      );
      expect(r.reasons.join(), isNot(contains('created:')), reason: 'no stack trace in reasons');
    });
  });

  group('errors.noLeak', () {
    test('a non-BleException thrown out of a scenario fails it', () async {
      final r = await _runOne(_scenario('self.leak', (ctx) async => throw ArgumentError('x')));
      expect(r, _failed('errors.noLeak: threw ArgumentError'));
      expect(r.reasons, hasLength(1));
    });

    test('an unhandled async error fails the scenario', () async {
      final r = await _runOne(
        _scenario('self.async', (ctx) async {
          unawaited(Future<void>.error(const FormatException('lost')));
        }),
      );
      expect(r, _failed('errors.noLeak: unhandled async error FormatException'));
    });

    test('an unhandled BleException fails the scenario, but not as a leak', () async {
      final r = await _runOne(_scenario('self.ble', (ctx) async => throw const BlePoweredOff()));
      expect(r, _failed('uncaught BleException'));
      expect(r.reasons.join(), isNot(contains('errors.noLeak')));
    });

    test('StateError is exempt from the type check only where documented', () async {
      final plain = await _runOne(_scenario('self.state', (ctx) async => throw StateError('x')));
      expect(plain, _failed('errors.noLeak: threw StateError'));

      final exempt = await _runOne(
        _scenario('self.state', (ctx) async => throw StateError('x'), allowsStateError: true),
      );
      expect(exempt, _failed('uncaught StateError'));
      expect(exempt.reasons.join(), isNot(contains('errors.noLeak')));
    });
  });

  group('harness.cleanup', () {
    test('a leftover timer fails the scenario and the run', () async {
      final report = await runConformance(
        FTarget(),
        scenarios: [
          _scenario('self.ok', _ok),
          _scenario('self.timer', (ctx) async {
            Timer.periodic(const Duration(seconds: 1), (_) {});
          }),
        ],
      );
      expect(report.passed, isFalse);
      expect(report.results.first.outcome, Outcome.pass);
      expect(report.results.last, _failed('harness.cleanup'));
    });

    test('a leftover session on the fake fails the scenario', () async {
      final r = await _runOne(
        _scenario('self.session', (ctx) async {
          final peer = ctx.fake!.peripherals.single;
          await BlePlatform.instance.connect(
            peer.id.value,
            PlatformConnectOptions(autoConnect: false),
          );
          expect(peer.connected, isTrue);
        }),
      );
      expect(r, _failed('harness.cleanup'));
      expect(r.reasons.join(), contains('fake-obc-conf'));
    });

    test('a running scan fails the scenario', () async {
      final r = await _runOne(
        _scenario('self.scan', (ctx) async {
          await BlePlatform.instance.startScan(
            1,
            const [],
            PlatformScanSettings(
              mode: PlatformScanMode.lowLatency,
              allowDuplicates: true,
              legacyOnly: false,
              phy: PlatformScanPhy.all,
            ),
          );
        }),
      );
      expect(r, _failed('harness.cleanup'));
    });

    test('a public scan left running fails on isScanning (runner check, any target)', () async {
      final r = await _runOne(
        _scenario('self.publicScan', (ctx) async {
          BleCentral.instance.scan().listen((_) {});
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }),
      );
      expect(r, _failed('harness.cleanup: isScanning last value is true'));
    });

    test('the isScanning check also runs after a body that throws', () async {
      final r = await _runOne(
        _scenario('self.publicScanThrows', (ctx) async {
          BleCentral.instance.scan().listen((_) {});
          await Future<void>.delayed(const Duration(milliseconds: 300));
          throw const BlePoweredOff();
        }),
      );
      expect(r, _failed('harness.cleanup: isScanning last value is true'));
      expect(r, _failed('uncaught BleException'));
    });

    test('an open BleSession fails on sessions (runner check, any target)', () async {
      final r = await _runOne(
        _scenario('self.openSession', (ctx) async {
          await BleCentral.instance.connect(ctx.fake!.peripherals.single.id);
        }),
      );
      expect(r, _failed('harness.cleanup: open session to fake-obc-conf (connected)'));
    });

    test('a session still connecting fails on sessions, also after a body that throws', () async {
      final r = await _runOne(
        _scenario('self.connectingSession', (ctx) async {
          final peer = ctx.fake!.peripherals.single..advertising = false;
          unawaited(BleCentral.instance.connect(peer.id).then((_) {}, onError: (Object _) {}));
          await Future<void>.delayed(const Duration(seconds: 1));
          throw const BlePoweredOff();
        }),
      );
      expect(r, _failed('harness.cleanup: open session to fake-obc-conf (connecting)'));
      expect(r, _failed('uncaught BleException'));
    });

    test('a disconnected BleSession passes', () async {
      final r = await _runOne(
        _scenario('self.closedSession', (ctx) async {
          final s = await BleCentral.instance.connect(ctx.fake!.peripherals.single.id);
          await s.disconnect();
        }),
      );
      expect(r.outcome, Outcome.pass, reason: r.reasons.join('\n'));
    });

    test('a public scan that is cancelled passes', () async {
      final r = await _runOne(
        _scenario('self.publicScanTidy', (ctx) async {
          final sub = BleCentral.instance.scan().listen((_) {});
          await Future<void>.delayed(const Duration(milliseconds: 300));
          await sub.cancel();
        }),
      );
      expect(r.outcome, Outcome.pass, reason: r.reasons.join('\n'));
    });

    test('a scenario that cleans up passes', () async {
      final r = await _runOne(
        _scenario('self.tidy', (ctx) async {
          final id = ctx.fake!.peripherals.single.id.value;
          await BlePlatform.instance.connect(id, PlatformConnectOptions(autoConnect: false));
          await BlePlatform.instance.disconnect(id);
          final timer = Timer.periodic(const Duration(seconds: 1), (_) {});
          await Future<void>.delayed(const Duration(seconds: 3));
          timer.cancel();
        }),
      );
      expect(r.outcome, Outcome.pass, reason: r.reasons.join('\n'));
    });
  });

  group('capability-gated (⚑)', () {
    // android34 has phy2M = true; ios18 has phy2M = false.
    Future<ScenarioResult> gated({required FakeProfile profile, Map<String, bool>? expected}) =>
        _runOne(
          _scenario('self.gated', _ok, capabilities: const ['phy2M']),
          target: FTarget(profile: profile, expectedCapabilities: expected),
        );

    test('runs when the recorded expectation is true and the device agrees', () async {
      expect((await gated(profile: FakeProfile.android34)).outcome, Outcome.pass);
    });

    test('skips only when the recorded expectation is false and the device agrees', () async {
      final r = await gated(profile: FakeProfile.ios18);
      expect(r.outcome, Outcome.skip);
      expect(r.reasons.join(), contains('phy2M'));
    });

    test('a would-be skip while the expectation is true fails', () async {
      final r = await gated(profile: FakeProfile.ios18, expected: {'phy2M': true});
      expect(r, _failed('phy2M'));
    });

    test('a device reporting true where false is recorded fails', () async {
      final r = await gated(profile: FakeProfile.android34, expected: {'phy2M': false});
      expect(r, _failed('phy2M'));
    });

    test('a missing expectation record fails', () async {
      final r = await gated(profile: FakeProfile.android34, expected: const {});
      expect(r, _failed('no recorded expectation'));
    });

    test('an unknown capability name fails that scenario, not the run', () async {
      final report = await runConformance(
        FTarget(),
        scenarios: [
          _scenario('self.typo', _ok, capabilities: const ['phy2m']),
          _scenario('self.ok', _ok),
        ],
      );
      expect(report.results.first, _failed('phy2m'));
      expect(report.results.last.outcome, Outcome.pass);

      // The recorded expectation exists but the device cannot report the name.
      final unknown = await _runOne(
        _scenario('self.typo', _ok, capabilities: const ['nope']),
        target: FTarget(expectedCapabilities: {'nope': true}),
      );
      expect(unknown, _failed('nope'));
    });

    test('a gated scenario that fails while expected is a failure, not a skip', () async {
      final r = await _runOne(
        _scenario(
          'self.gatedThrows',
          (ctx) async => throw const BleNotSupported(feature: 'phy2M'),
          capabilities: const ['phy2M'],
        ),
      );
      expect(r.outcome, Outcome.fail);
    });

    test('a skipped scenario does not fail the run', () async {
      final report = await runConformance(
        FTarget(profile: FakeProfile.ios18),
        scenarios: [
          _scenario('self.gated', _ok, capabilities: const ['phy2M']),
        ],
      );
      expect(report.passed, isTrue);
      expect(report.toString(), contains('SKIP self.gated'));
    });
  });

  group('F target', () {
    test('installs a fresh fake with the conformance peer and fake time', () async {
      final seen = <String>[];
      final s = _scenario('self.fixture', (ctx) async {
        expect(ctx.target, TargetKind.f);
        expect(ctx.fake!.peripherals.map((p) => p.id.value), ['fake-obc-conf']);
        expect(BlePlatform.instance, same(ctx.fake));
        // An hour passes on the fake clock only.
        await Future<void>.delayed(const Duration(hours: 1));
        // A future completed on the real microtask queue (cancel of a broadcast subscription).
        await StreamController<int>.broadcast().stream.listen((_) {}).cancel();
        await Future<void>.delayed(const Duration(seconds: 1));
        seen.add('done');
      });
      final watch = Stopwatch()..start();
      expect((await _runOne(s)).outcome, Outcome.pass);
      expect(seen, ['done']);
      expect(watch.elapsed, lessThan(const Duration(seconds: 30)));
    });
  });
}
