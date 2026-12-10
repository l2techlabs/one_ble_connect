import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.timeout — the stream closes normally (no error) at `timeout` (B-SC-2). On F time is fake,
/// so the close is checked to the millisecond window around 2 s.
final Scenario scanTimeout = Scenario(
  id: 'scan.timeout',
  rules: const ['B-SC-2'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    final f = ctx.fake != null;
    final results = <ScanResult>[];
    final errors = <Object>[];
    var closed = false;
    final sub = BleCentral.instance
        .scan(timeout: const Duration(seconds: 2))
        .listen(results.add, onError: errors.add, onDone: () => closed = true);
    await Future<void>.delayed(Duration(milliseconds: f ? 1999 : 1800));
    expect(closed, isFalse, reason: 'still open before the timeout');
    await Future<void>.delayed(Duration(milliseconds: f ? 2 : 1000));
    expect(closed, isTrue, reason: 'closed at the timeout');
    expect(errors, isEmpty, reason: 'closes normally');
    expect(results.where(isPeer), isNotEmpty);
    await sub.cancel();
  },
);
