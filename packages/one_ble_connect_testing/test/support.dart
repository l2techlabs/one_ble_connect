import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

/// Collects every event of [stream].
List<T> collect<T>(Stream<T> stream) {
  final events = <T>[];
  stream.listen(events.add);
  return events;
}

/// A PlatformException with bridge [code] and, if given, these details.
Matcher platformError(
  String code, {
  int? nativeCode,
  String? domain,
  String? nativeName,
  List<String>? permissions,
}) => isA<PlatformException>()
    .having((e) => e.code, 'code', code)
    .having((e) => e.details, 'details', isA<PlatformErrorDetails>())
    .having((e) => (e.details as PlatformErrorDetails).code.name, 'details.code', code)
    .having(
      (e) => (e.details as PlatformErrorDetails).nativeCode,
      'nativeCode',
      nativeCode ?? anything,
    )
    .having(
      (e) => (e.details as PlatformErrorDetails).nativeDomain,
      'nativeDomain',
      domain ?? anything,
    )
    .having(
      (e) => (e.details as PlatformErrorDetails).nativeName,
      'nativeName',
      nativeName ?? anything,
    )
    .having(
      (e) => (e.details as PlatformErrorDetails).permissions,
      'permissions',
      permissions ?? anything,
    );

/// Throws a [platformError].
Matcher throwsPlatform(String code, {int? nativeCode, String? domain, List<String>? permissions}) =>
    throwsA(platformError(code, nativeCode: nativeCode, domain: domain, permissions: permissions));

final BleUuid svc = BleUuid.short(0x180d);
final BleUuid chr = BleUuid.short(0x2a37);

/// A peripheral with one service holding [characteristics] (default: one read/write/notify one).
VirtualPeripheral peripheral({
  String id = 'p1',
  List<VirtualCharacteristic>? characteristics,
  VirtualAdvertisement advertisement = const VirtualAdvertisement(),
}) => VirtualPeripheral(
  id: DeviceId(id),
  name: 'gap-$id',
  advertisement: advertisement,
  services: [
    VirtualService(
      uuid: svc,
      characteristics:
          characteristics ??
          [
            VirtualCharacteristic(
              uuid: chr,
              properties: const CharacteristicProperties(read: true, write: true, notify: true),
              value: const [1, 2, 3],
            ),
          ],
    ),
  ],
);

/// Connects to [p] and discovers; returns the services.
Future<List<PlatformService>> connectAndDiscover(FakeBle fake, VirtualPeripheral p) async {
  if (!fake.peripherals.contains(p)) fake.addPeripheral(p);
  await fake.connect(p.id.value, PlatformConnectOptions(autoConnect: false));
  return fake.discoverServices(p.id.value);
}

/// Handle of the first characteristic [uuid] in [services].
int charHandle(List<PlatformService> services, BleUuid uuid, {int index = 0}) => services
    .expand((s) => s.characteristics)
    .where((c) => c.uuid == uuid.value)
    .elementAt(index)
    .handle;

/// Lets microtasks and zero timers run.
Future<void> settle() => pumpEventQueue();

/// Tracks [future] without awaiting it; the returned function reads its outcome (fake-time tests).
({Object? value, Object? error, bool done}) Function() track<T>(Future<T> future) {
  Object? value;
  Object? error;
  var done = false;
  unawaited(
    future.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    ),
  );
  return () => (value: value, error: error, done: done);
}

/// Scan settings for startScan.
PlatformScanSettings scanSettings({bool allowDuplicates = true, bool legacyOnly = false}) =>
    PlatformScanSettings(
      mode: PlatformScanMode.lowLatency,
      allowDuplicates: allowDuplicates,
      legacyOnly: legacyOnly,
      phy: PlatformScanPhy.all,
    );
