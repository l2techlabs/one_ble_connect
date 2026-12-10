import 'package:flutter_test/flutter_test.dart' show TestFailure;
import 'package:one_ble_connect/one_ble_connect.dart';

import 'scenario.dart';
import 'scenarios.dart' as registry;

/// What a target observed while running one scenario body.
final class TargetRun {
  /// A run record; see the fields.
  const TargetRun({
    this.error,
    this.uncaught = const [],
    this.cleanup = const [],
    this.completed = true,
  });

  /// What the body threw, if anything.
  final Object? error;

  /// Errors no one handled (the zone's uncaught errors).
  final List<Object> uncaught;

  /// harness.cleanup violations found after the body ended (empty = clean).
  final List<String> cleanup;

  /// False when the body never finished (it waited on something that never came).
  final bool completed;
}

/// A backend the suite runs against: F now, E and P from T-303 / T-304.
abstract interface class ConformanceTarget {
  /// Which target this is.
  TargetKind get kind;

  /// The bench / CI config record: expected value of ⚑ capability [name] on this device (null =
  /// not recorded).
  bool? expectedCapability(String name);

  /// The value the device reports for capability [name] (api.md §2.1).
  Future<bool> reportedCapability(String name);

  /// Runs [body] on a clean fixture, then checks harness.cleanup and tears the fixture down.
  Future<TargetRun> execute(Future<void> Function(ScenarioContext ctx) body);
}

/// A scenario's outcome.
enum Outcome {
  /// Passed every check.
  pass,

  /// A check or a harness assertion failed.
  fail,

  /// ⚑ capability expected and reported `false`.
  skip,
}

/// The outcome of one scenario on one target.
final class ScenarioResult {
  /// A result; see the fields.
  const ScenarioResult(this.id, this.outcome, this.reasons);

  /// Scenario id.
  final String id;

  /// Pass, fail or skip.
  final Outcome outcome;

  /// Why it failed or skipped.
  final List<String> reasons;

  @override
  String toString() =>
      ['${outcome.name.toUpperCase()} $id', ...reasons.map((r) => '  $r')].join('\n');
}

/// All results of one run.
final class ConformanceReport {
  /// A report of [results], in run order.
  const ConformanceReport(this.results);

  /// One result per selected scenario.
  final List<ScenarioResult> results;

  /// True when no scenario failed. Skips do not fail a run.
  bool get passed => results.every((r) => r.outcome != Outcome.fail);

  @override
  String toString() => results.join('\n');
}

/// Runs the scenarios for [target] (default: every registered one) whose id is [select] or starts
/// with `[select].` (null = all), in order. A selection with no scenario for the target is an
/// [ArgumentError].
Future<ConformanceReport> runConformance(
  ConformanceTarget target, {
  String? select,
  List<Scenario>? scenarios,
}) async {
  final selected = (scenarios ?? registry.scenarios)
      .where((s) => s.targets.contains(target.kind))
      .where((s) => select == null || s.id == select || s.id.startsWith('$select.'))
      .toList();
  if (selected.isEmpty) {
    throw ArgumentError.value(select, 'select', 'no scenario for ${target.kind.name}');
  }
  return ConformanceReport([for (final s in selected) await _runScenario(target, s)]);
}

Future<ScenarioResult> _runScenario(ConformanceTarget target, Scenario s) async {
  ScenarioResult result(Outcome o, List<String> reasons) => ScenarioResult(s.id, o, reasons);

  // ⚑ rule: skip only when the recorded expectation is false and the device agrees.
  final gate = <String>[];
  var skip = false;
  for (final name in s.capabilities) {
    final bool? expected;
    final bool reported;
    try {
      expected = target.expectedCapability(name);
      if (expected == null) {
        gate.add('⚑ $name: no recorded expectation for ${target.kind.name}');
        continue;
      }
      reported = await target.reportedCapability(name);
    } on Object catch (e) {
      // e.g. a name that is not an api.md §2.1 capability: fail this scenario, not the run.
      gate.add('⚑ $name: cannot read the capability: $e');
      continue;
    }
    if (reported != expected) {
      gate.add('⚑ $name: device reports $reported, recorded expectation is $expected');
    } else if (!expected) {
      skip = true;
    }
  }
  if (gate.isNotEmpty) return result(Outcome.fail, gate);
  if (skip) return result(Outcome.skip, ['⚑ ${s.capabilities.join(', ')}: expected false']);

  // Target-agnostic harness.cleanup checks run through the public API inside the target's fixture,
  // right after the body, whether it passed or threw (T-216a review S5).
  final publicCleanup = <String>[];
  final run = await target.execute((ctx) async {
    try {
      await s.run(ctx);
    } finally {
      publicCleanup.addAll(await _publicCleanup());
    }
  });
  final reasons = [
    if (!run.completed) 'did not complete (waits on something that never comes)',
    if (run.error case final Object e) _classify(s, e, 'threw'),
    for (final e in run.uncaught) _classify(s, e, 'unhandled async error'),
    for (final c in [...publicCleanup, ...run.cleanup]) 'harness.cleanup: $c',
  ];
  return result(reasons.isEmpty ? Outcome.pass : Outcome.fail, reasons);
}

/// harness.cleanup through the public API, the same on every target: `isScanning` last value
/// `false` and no open session in `BleCentral.sessions` (connecting or connected). Advertising
/// joins when the core has it (T-215b).
Future<List<String>> _publicCleanup() async {
  final found = <String>[];
  try {
    if (await BleCentral.instance.isScanning.first) {
      found.add('isScanning last value is true (a scan is still running)');
    }
  } on Object catch (e) {
    found.add('isScanning could not be read: $e');
  }
  try {
    for (final s in BleCentral.instance.sessions) {
      found.add('open session to ${s.deviceId.value} (${s.state.name})');
    }
  } on Object catch (e) {
    found.add('sessions could not be read: $e');
  }
  return found;
}

String _classify(Scenario s, Object e, String how) => switch (e) {
  TestFailure() => 'assertion failed: ${e.message}',
  BleException() => '$how: uncaught BleException $e',
  StateError() when s.allowsStateError => '$how: uncaught StateError $e',
  _ => 'errors.noLeak: $how ${e.runtimeType}: $e',
};
