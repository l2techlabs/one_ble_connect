import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

// Shared by the scan.* scenarios: the OBC-CONF advertisement (docs/spec/obc-conf.md) and, on F,
// decoy advertisers next to the peer so a filter must also leave devices out.

/// OBC-CONF GAP name and complete local name.
const String peerName = 'OBC-CONF';

/// The OBC-CONF primary service.
final BleUuid peerService = BleUuid.parse('4f424300-0000-4000-8000-000000000001');

/// The public address the peer advertises on.
const String peerAddress = '02:0B:C0:00:00:01';

/// Manufacturer company id of the peer (reserved for testing); its payload is `01 02`.
const int peerCompany = 0xffff;

/// Service data UUID of the peer (scan response); its payload is `aa bb`.
final BleUuid peerServiceData = BleUuid.short(0xfff0);

/// The OBC-CONF peer on F.
const DeviceId fakePeer = DeviceId('fake-obc-conf');

/// F only: name `OBC-CONF-2`; company 0xffff with `01 03`; service data 0xfff0 `aa cc`; service
/// 0x180d. Passes the prefix, presence and masked filters the peer passes, fails the exact ones.
const DeviceId decoyPrefix = DeviceId('decoy-prefix');

/// F only: name `Other`; company 0x0059 with `09 09`; service 0x180d; no service data.
const DeviceId decoyOther = DeviceId('decoy-other');

/// Long enough on every target to see each advertiser several times (F: 100 ms intervals).
const Duration scanWindow = Duration(seconds: 1);

/// Adds the decoys on F; elsewhere the other advertisers are whatever is around.
void addDecoys(ScenarioContext ctx) {
  ctx.fake
    ?..addPeripheral(
      VirtualPeripheral(
        id: decoyPrefix,
        name: 'OBC-CONF-2',
        advertisement: VirtualAdvertisement(
          advertisingData: AdvertiseData(
            localName: 'OBC-CONF-2',
            serviceUuids: [BleUuid.short(0x180d)],
            manufacturerData: const {
              peerCompany: [0x01, 0x03],
            },
            serviceData: {
              peerServiceData: const [0xaa, 0xcc],
            },
          ),
          address: '02:0B:C0:00:00:02',
        ),
      ),
    )
    ..addPeripheral(
      VirtualPeripheral(
        id: decoyOther,
        name: 'Other',
        advertisement: VirtualAdvertisement(
          advertisingData: AdvertiseData(
            localName: 'Other',
            serviceUuids: [BleUuid.short(0x180d)],
            manufacturerData: const {
              0x0059: [0x09, 0x09],
            },
          ),
          address: '02:0B:C0:00:00:03',
        ),
      ),
    );
}

/// Scans for [scanWindow] and returns every result.
Future<List<ScanResult>> scanFor({
  List<ScanFilter> filters = const [],
  ScanOptions options = const ScanOptions(),
}) => BleCentral.instance.scan(filters: filters, options: options, timeout: scanWindow).toList();

/// The result is the OBC-CONF peer.
bool isPeer(ScanResult r) => r.advertisement.localName == peerName;

/// The peer was found (unless [peerFound] is false) and every result satisfies [condition]. On F
/// the set of devices found is exactly [onF].
void expectFound(
  ScenarioContext ctx,
  List<ScanResult> results,
  bool Function(ScanResult r) condition, {
  required Set<DeviceId> onF,
  required String reason,
  bool peerFound = true,
}) {
  if (peerFound) expect(results.where(isPeer), isNotEmpty, reason: '$reason: the peer is found');
  for (final r in results) {
    expect(condition(r), isTrue, reason: '$reason: ${r.deviceId.value} passed the filter');
  }
  if (ctx.fake != null) {
    expect({for (final r in results) r.deviceId}, onF, reason: reason);
  }
}

/// A scan listened to until it closes (or [Recorded.cancel]): results and errors in order. A body
/// that reads [errors] must assert their types itself.
final class Recorded {
  Recorded._(Stream<ScanResult> s) {
    sub = s.listen(results.add, onError: errors.add, onDone: _done.complete);
  }

  /// Results so far.
  final List<ScanResult> results = [];

  /// Error events so far.
  final List<Object> errors = [];
  final Completer<void> _done = Completer<void>();

  /// The subscription.
  late final StreamSubscription<ScanResult> sub;

  /// Completes when the stream closed.
  Future<void> get done => _done.future;

  /// Whether the stream closed.
  bool get closed => _done.isCompleted;

  /// Cancels the subscription (stops the scan).
  Future<void> cancel() => sub.cancel();
}

/// Listens to [s] and records its events.
Recorded record(Stream<ScanResult> s) => Recorded._(s);

/// Native scan starts the fake saw (F only).
List<FakeCall> nativeStarts(FakeBle fake) =>
    fake.calls.where((c) => c.operation == 'startScan').toList();

/// F only: switches the fake to [profile]; capabilities are recomputed when the radio comes back
/// on (B-LC-4).
Future<void> switchProfile(FakeBle fake, FakeProfile profile) async {
  fake
    ..profile = profile
    ..nativeAdapterState = AdapterState.poweredOff
    ..nativeAdapterState = AdapterState.poweredOn;
  await Future<void>.delayed(Duration.zero);
}

/// [data] starts with [prefix].
bool startsWith(List<int>? data, List<int> prefix) {
  if (data == null || data.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (data[i] != prefix[i]) return false;
  }
  return true;
}
