import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

/// Where a scenario runs (conformance.md "Setup"). PP and M are not run by this runner.
enum TargetKind {
  /// Fake backend with fake time (CI).
  f,

  /// Android emulator + Bumble peer over netsim (CI, T-303).
  e,

  /// Real phone + Bumble on a USB dongle (bench, T-304).
  p,
}

/// What a scenario body gets from the target it runs on.
final class ScenarioContext {
  /// A context for [target]; [fake] is set on F only.
  ScenarioContext({required this.target, this.fake, DateTime Function()? now})
    : now = now ?? DateTime.now;

  /// The target the scenario runs on.
  final TargetKind target;

  /// The target's clock (F: fake time, the clock the fake stamps scan results with).
  final DateTime Function() now;

  /// The installed fake (F only, null elsewhere), with the conformance peer already added.
  final FakeBle? fake;
}

/// One row of docs/spec/conformance.md: a behaviour check run against a target.
final class Scenario {
  /// A scenario; see the fields.
  const Scenario({
    required this.id,
    required this.rules,
    required this.targets,
    required this.run,
    this.capabilities = const [],
    this.allowsStateError = false,
  });

  /// The conformance.md id, e.g. `logs.level`.
  final String id;

  /// The behavior.md rules it checks, e.g. `B-LG-1`.
  final List<String> rules;

  /// The automated targets of its conformance.md row.
  final Set<TargetKind> targets;

  /// ⚑ capabilities (api.md §2.1 names) that gate it: skipped only when the recorded expectation
  /// for the target is `false` for one of them (conformance.md "Capability-gated scenarios").
  final List<String> capabilities;

  /// Only `scan.secondListen`: an escaped Dart `StateError` is not reported as an `errors.noLeak`
  /// violation. It changes only the failure wording: an escaped error still fails the scenario.
  final bool allowsStateError;

  /// The scenario body. It throws (e.g. a failed `expect`) to fail and must leave nothing running.
  final Future<void> Function(ScenarioContext ctx) run;
}
