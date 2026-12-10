import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.states — `states`: `connecting → connected → disconnecting → closed` on `disconnect()`,
/// `states` completes right after `closed`; a peer drop with the default policy (`none`) →
/// `closed` (B-CN-5, B-CN-6 `none`). The session is in `sessions` from the call on, so its
/// `connecting` state is observable there.
///
/// Not yet: the `connected → reconnecting → connected` / `→ closed` part (reconnect policies,
/// T-211, adds it here). The peer drop runs on F only until the control point can be written on
/// E/P (`BleSession.write`, T-208b).
final Scenario connectStates = Scenario(
  id: 'connect.states',
  rules: const ['B-CN-5'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final id = await peerId(ctx);
    final central = BleCentral.instance;

    final connecting = central.connect(id);
    final log = StateLog(central.sessions.single);
    final session = await connecting;
    expect(session.state, SessionState.connected);
    await session.disconnect();
    await Future<void>.delayed(Duration.zero);
    expect(log.states, [
      SessionState.connecting,
      SessionState.connected,
      SessionState.disconnecting,
      SessionState.closed,
    ]);
    expect(log.done, isTrue, reason: 'states completes after closed');
    expect(session.state, SessionState.closed);

    // A listener after closed gets `closed`, then done.
    final late = StateLog(session);
    await Future<void>.delayed(Duration.zero);
    expect(late.states, [SessionState.closed]);
    expect(late.done, isTrue);

    if (ctx.fake case final fake?) {
      final again = await central.connect(id);
      final dropped = StateLog(again);
      fakePeerOf(fake).disconnect();
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(dropped.states, [SessionState.connected, SessionState.closed]);
      expect(dropped.done, isTrue);
      expectNoSession('a closed session leaves sessions');
    }
  },
);
