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

  test('every ⚑ capability is a bool field of api.md §2.1', () {
    final api = File('../../docs/spec/api.md').readAsStringSync();
    final section = api.substring(api.indexOf('### 2.1'), api.indexOf('## 3.'));
    final names = {
      for (final line in section.split('\n').where((l) => l.startsWith('| ')))
        for (final m in RegExp(r'`(\w+)`(?! \((?:int|Set))').allMatches(line)) m[1]!,
    };
    expect(names, containsAll(['phy2M', 'extendedAdvertisingScan', 'periodicAdvertising']));
    for (final s in scenarios) {
      for (final c in s.capabilities) {
        expect(names, contains(c), reason: '${s.id} gates on $c');
      }
    }
  });

  test('Phase 2 scenarios are registered', () {
    expect(
      scenarios.map((s) => s.id),
      containsAll([
        'logs.level',
        'adapter.state.initial',
        'adapter.state.getter',
        'adapter.state.iosResetting',
        'adapter.capabilities.refresh',
        'adapter.capabilities.values',
        'adapter.requestEnable',
        'adapter.openSettings',
        'errors.unsupportedEarly',
        'adapter.prepare.misconfigured',
        'adapter.prepare.ready',
        'adapter.prepare.states',
        'adapter.permissions.details',
        'adapter.locationOff',
        'adapter.locationOff.scanForLocation',
        'adapter.state.unknownWait',
        'adapter.state.unknownUnauthorized',
        'scan.single',
        'scan.secondListen',
        'scan.timeout',
        'scan.isScanning',
        'scan.filter.service',
        'scan.filter.name',
        'scan.filter.namePrefix',
        'scan.filter.manufacturer',
        'scan.filter.serviceData',
        'scan.filter.deviceIds',
        'scan.filter.or',
        'scan.filter.address',
        'scan.advertisement.parse',
      ]),
    );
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
