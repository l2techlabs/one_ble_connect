import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.cancelNoop — `cancelConnect(id)` with nothing pending completes without an error and
/// without a native call (B-CN-4); also with a connected session, which it leaves connected.
final Scenario connectCancelNoop = Scenario(
  id: 'connect.cancelNoop',
  rules: const ['B-CN-4'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final central = BleCentral.instance;
    await central.cancelConnect(fakePeer);
    expect(fake.calls, isEmpty, reason: 'nothing pending: no native call');

    final session = await central.connect(fakePeer);
    fake.clearCalls();
    await central.cancelConnect(fakePeer);
    expect(fake.calls, isEmpty, reason: 'connected, nothing pending: no native call');
    expect(session.state, SessionState.connected);
    await session.disconnect();
  },
);
