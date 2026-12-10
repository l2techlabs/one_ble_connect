import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';

/// adapter.state.unknownWait — an operation that needs the radio (`scan()`), called while the state
/// is `unknown`, waits up to 2 s for a definite state, then fails `BlePoweredOff` (B-AD-2). Fake
/// time: exactly 2 s. No native scan starts.
final Scenario adapterStateUnknownWait = Scenario(
  id: 'adapter.state.unknownWait',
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
    await Future<void>.delayed(const Duration(milliseconds: 1999));
    expect(errors, isEmpty, reason: 'still waiting at 1.999 s');
    expect(closed, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 1));
    expect(errors, [isA<BlePoweredOff>()], reason: 'fails at 2 s');
    expect(closed, isTrue, reason: 'one error, then close');
    expect(fake.calls.map((c) => c.operation), isNot(contains('startScan')));
    await sub.cancel();
  },
);
