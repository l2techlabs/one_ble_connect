// The conformance suite on F: every registered scenario with an F target, one test each.
// Select with `flutter test --plain-name logs.` (an id or id prefix).
import 'dart:io';

import 'package:conformance/conformance.dart';
import 'package:flutter_test/flutter_test.dart';

import 'f_target.dart';

void main() {
  test('scenario ids are unique', () {
    final ids = scenarios.map((s) => s.id).toList();
    expect(ids.toSet().length, ids.length);
  });

  test('every scenario id is a row of docs/spec/conformance.md', () {
    final spec = File('../../docs/spec/conformance.md').readAsStringSync();
    for (final s in scenarios) {
      expect(spec, contains('| ${s.id} |'), reason: s.id);
    }
  });

  test('Phase 2 scenarios are registered', () {
    expect(scenarios.map((s) => s.id), contains('logs.level'));
  });

  group('F', () {
    for (final s in scenarios.where((s) => s.targets.contains(TargetKind.f))) {
      test(s.id, () async {
        final report = await runConformance(FTarget(), scenarios: [s]);
        final result = report.results.single;
        if (result.outcome == Outcome.skip) markTestSkipped(result.toString());
        expect(result.outcome, isNot(Outcome.fail), reason: result.toString());
      });
    }
  });
}
