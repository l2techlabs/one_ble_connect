import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.disconnect.idempotent — `disconnect()` twice at once and once more after `closed`:
/// every call completes without an error, `states` shows one `closed` (B-CN-8). F: one native
/// disconnect.
final Scenario connectDisconnectIdempotent = Scenario(
  id: 'connect.disconnect.idempotent',
  rules: const ['B-CN-8'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final session = await BleCentral.instance.connect(await peerId(ctx));
    final log = StateLog(session);
    await Future.wait([session.disconnect(), session.disconnect()]);
    await session.disconnect();
    await Future<void>.delayed(Duration.zero);
    expect(log.states.where((s) => s == SessionState.closed), hasLength(1));
    expect(log.done, isTrue);
    expect(session.state, SessionState.closed);
    expectNoSession('closed');
    if (ctx.fake case final fake?) {
      expect(nativeCount(fake, 'disconnect'), 1, reason: 'one native disconnect');
    }
  },
);
