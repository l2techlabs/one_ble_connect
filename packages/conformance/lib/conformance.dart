/// Conformance scenarios shared by the fake backend and real platforms (docs/spec/conformance.md).
///
/// The runner and the first scenario arrive in T-216a; feature tasks add their scenarios.
library;

/// A named behaviour check; `run` executes it against the backend under test.
typedef Scenario = ({String id, Future<void> Function() run});

/// Every registered scenario.
final List<Scenario> scenarios = <Scenario>[];
