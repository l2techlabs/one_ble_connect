import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.state.unknownUnauthorized — `scan()` called while the state is `unknown`; the state then
/// becomes `unauthorized` → `BlePermissionDenied` as soon as it arrives, then close (B-AD-2). No
/// native scan starts.
final Scenario adapterStateUnknownUnauthorized = Scenario(
  id: 'adapter.state.unknownUnauthorized',
  rules: const ['B-AD-2'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!..nativeAdapterState = AdapterState.unknown;
    final errors = <Object>[];
    var closed = false;
    final sub = BleCentral.instance.scan().listen(
      (_) {},
      onError: errors.add,
      onDone: () => closed = true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(errors, isEmpty);
    fake.nativeAdapterState = AdapterState.unauthorized;
    await Future<void>.delayed(Duration.zero);
    expect(errors, [isA<BlePermissionDenied>()], reason: 'fails when unauthorized arrives');
    expect(closed, isTrue, reason: 'one error, then close');
    expect(fake.calls.map((c) => c.operation), isNot(contains('startScan')));
    await sub.cancel();
  },
);
