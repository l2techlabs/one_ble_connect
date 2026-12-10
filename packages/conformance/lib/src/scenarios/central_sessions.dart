import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// central.sessions — `sessions` lists the open sessions, from the `connect` call (still
/// connecting) until `closed`; a session leaves the list when it reaches `closed` (B-CN-1,
/// B-CN-5). The list is a copy.
final Scenario centralSessions = Scenario(
  id: 'central.sessions',
  rules: const ['B-CN-1', 'B-CN-5'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final id = await peerId(ctx);
    expectNoSession('none before connect');
    final pending = central.connect(id);
    expect(central.sessions.map((s) => (s.deviceId, s.state)), [
      (id, SessionState.connecting),
    ], reason: 'listed from the connect call');
    final session = await pending;
    final list = central.sessions;
    expect(list, [session]);
    expect(await central.connect(id), same(session), reason: 'one session per device (B-CN-1)');
    expect(central.sessions, [session], reason: 'still one');
    bool? listedAtClosed;
    final sub = session.states.listen((s) {
      if (s == SessionState.closed) listedAtClosed = central.sessions.contains(session);
    });
    try {
      await session.disconnect();
    } finally {
      await sub.cancel();
    }
    expect(listedAtClosed, isFalse, reason: 'gone from the list when it reaches closed');
    expectNoSession('closed after disconnect');
    expect(list, [session], reason: 'an earlier list is a copy and does not change');
  },
);
