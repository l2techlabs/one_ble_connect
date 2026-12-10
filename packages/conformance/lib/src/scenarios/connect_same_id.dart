import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// connect.sameId — concurrent and repeated `connect(id)` return one session; the first call's
/// options win (B-CN-1). F checks "first options win" on the native calls (the first call has
/// `discover: false`, so no discovery happens); on E the `gatt == null` check joins with T-208a.
final Scenario connectSameId = Scenario(
  id: 'connect.sameId',
  rules: const ['B-CN-1'],
  targets: const {TargetKind.f, TargetKind.e},
  run: (ctx) async {
    final id = await peerId(ctx);
    final central = BleCentral.instance;
    final first = central.connect(id, options: const ConnectOptions(discover: false));
    final second = central.connect(id);
    final sessions = await Future.wait([first, second]);
    try {
      expect(sessions[1], same(sessions[0]), reason: 'concurrent connects share one attempt');
      expect(await central.connect(id), same(sessions[0]), reason: 'repeated connect');
      expect(central.sessions, [sessions[0]]);
      if (ctx.fake case final fake?) {
        expect(nativeCount(fake, 'connect'), 1, reason: 'one native attempt');
        expect(nativeCount(fake, 'discoverServices'), 0, reason: "the first call's options win");
      }
    } finally {
      await sessions[0].disconnect();
    }
  },
);
