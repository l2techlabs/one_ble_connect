import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.basic — `connect` completes with a `connected` session after the link, the MTU request
/// and the discovery (B-CN-2, D-23). F checks the native calls happened before `connect`
/// completed; `mtu` / `gatt` (T-212a / T-208a) join the check on every target once they exist.
final Scenario connectBasic = Scenario(
  id: 'connect.basic',
  rules: const ['B-CN-2'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final id = await peerId(ctx);
    final session = await BleCentral.instance.connect(id);
    try {
      expect(session.deviceId, id);
      expect(session.state, SessionState.connected);
      expect(BleCentral.instance.sessions, [session]);
      if (ctx.fake case final fake?) {
        expect(
          [
            for (final c in fake.calls)
              if (c.operation case 'connect' || 'requestMtu' || 'discoverServices') c.operation,
          ],
          ['connect', 'requestMtu', 'discoverServices'],
          reason: 'link, then MTU, then discovery, all before connect completed',
        );
        expect(
          fake.calls.firstWhere((c) => c.operation == 'requestMtu').arguments.last,
          517,
          reason: 'D-4: 517 requested',
        );
      }
    } finally {
      await session.disconnect();
    }
    expectNoSession('closed after disconnect');
  },
);
