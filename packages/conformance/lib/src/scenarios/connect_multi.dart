import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';
import 'scan_support.dart' show peerService;

/// connect.multi — three peers connected at once; one session ending never affects the others
/// (B-CN-10). The check that each session's GATT queue is independent (a read on every session
/// while another one times out) joins with `BleSession.read` in T-208b.
final Scenario connectMulti = Scenario(
  id: 'connect.multi',
  rules: const ['B-CN-10'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final central = BleCentral.instance;
    final ids = await _threePeers(ctx);
    final sessions = await Future.wait(ids.map(central.connect));
    try {
      expect(sessions.map((s) => s.deviceId), ids);
      expect(sessions.map((s) => s.state), everyElement(SessionState.connected));
      expect(central.sessions.toSet(), sessions.toSet());

      // The app ends the first; the others stay connected.
      await sessions[0].disconnect();
      expect(sessions[0].state, SessionState.closed);
      expect(sessions.skip(1).map((s) => s.state), everyElement(SessionState.connected));

      // F: the second peer drops the link; only its session closes.
      if (ctx.fake case final fake?) {
        final log = StateLog(sessions[1]);
        fake.peripherals.firstWhere((p) => p.id == ids[1]).disconnect();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(log.states.last, SessionState.closed);
        expect(sessions[2].state, SessionState.connected);
        expect(central.sessions, [sessions[2]]);
      }
    } finally {
      for (final s in sessions) {
        await s.disconnect();
      }
    }
    expectNoSession('every session closed');
  },
);

/// Three OBC-CONF peers: on F the fake's peer and two more; elsewhere the first three distinct
/// devices a scan finds that advertise OBC-CONF (conformance.md "Peer", multiple peers).
Future<List<DeviceId>> _threePeers(ScenarioContext ctx) async {
  if (ctx.fake case final fake?) {
    const more = [DeviceId('fake-obc-conf-2'), DeviceId('fake-obc-conf-3')];
    for (final id in more) {
      fake.addPeripheral(VirtualPeripheral.conformancePeer(id: id));
    }
    return [fakePeer, ...more];
  }
  final found = <DeviceId>{};
  await for (final r in BleCentral.instance.scan(
    filters: [
      ScanFilter(services: [peerService]),
    ],
    timeout: const Duration(seconds: 20),
  )) {
    found.add(r.deviceId);
    if (found.length == 3) break;
  }
  expect(found, hasLength(3), reason: 'three OBC-CONF peers advertise');
  return found.toList();
}
