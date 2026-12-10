import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

export 'scan_support.dart' show fakePeer;

// Shared by the connect.* scenarios.

/// The OBC-CONF control point (docs/spec/obc-conf.md).
final BleUuid controlPoint = BleUuid.parse('4f424300-0000-4000-8000-0000000001ff');

/// Control point `08 nn`: accept the next nn connections and terminate each before the ATT MTU
/// exchange (obc-conf.md).
const int cmdRejectConnections = 0x08;

/// The peer's id: on F the fake's id; elsewhere the first device a scan finds that advertises
/// OBC-CONF.
Future<DeviceId> peerId(ScenarioContext ctx) async {
  if (ctx.fake != null) return fakePeer;
  final r = await BleCentral.instance
      .scan(
        filters: [
          ScanFilter(services: [peerService]),
        ],
        timeout: const Duration(seconds: 10),
      )
      .first;
  return r.deviceId;
}

/// The peer on F.
VirtualPeripheral fakePeerOf(FakeBle fake) => fake.peripherals.firstWhere((p) => p.id == fakePeer);

/// F only: sends a control point command to the virtual peer directly, as the Bumble peer would
/// receive it over a connection (E/P need `BleSession.write`, T-208b).
Future<void> fakeCommand(FakeBle fake, List<int> command) async {
  final c = fakePeerOf(fake).characteristic(peerService, controlPoint);
  await c.onWrite!(Uint8List.fromList(command), true);
}

/// Native calls of [operation] the fake saw (F only).
int nativeCount(FakeBle fake, String operation) =>
    fake.calls.where((c) => c.operation == operation).length;

/// Records a session's states until it closes.
final class StateLog {
  /// Starts recording [s].
  StateLog(BleSession s) {
    s.states.listen(states.add, onDone: () => done = true);
  }

  /// The states seen so far.
  final List<SessionState> states = [];

  /// Whether `states` completed.
  bool done = false;
}

/// No session is left in [BleCentral.sessions].
void expectNoSession(String reason) =>
    expect(BleCentral.instance.sessions, isEmpty, reason: reason);
