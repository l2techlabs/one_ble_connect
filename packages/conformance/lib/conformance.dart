/// Conformance scenarios shared by the fake backend and real platforms (docs/spec/conformance.md).
///
/// `runConformance` runs the registered `scenarios` against a `ConformanceTarget` and checks the
/// harness assertions around each one. See README.md for adding a scenario.
library;

export 'src/runner.dart';
export 'src/scenario.dart';
export 'src/scenarios.dart';
