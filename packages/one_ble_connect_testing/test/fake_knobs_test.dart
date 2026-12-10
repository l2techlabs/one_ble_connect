// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/clock.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'support.dart';

/// Method names of BleHostApi in the Pigeon schema.
List<String> hostApiMethods() {
  final schema = File(
    '../one_ble_connect_platform_interface/pigeons/ble_api.dart',
  ).readAsStringSync();
  final body = schema.substring(
    schema.indexOf('abstract class BleHostApi'),
    schema.indexOf('@EventChannelApi'),
  );
  return [
    for (final m in RegExp(r'^  [\w<>?, ]+ (\w+)\(', multiLine: true).allMatches(body)) m[1]!,
  ];
}

void main() {
  tearDown(FakeBle.uninstall);

  test('the library exports exactly the api.md §10.2 types', () {
    final source = File('lib/one_ble_connect_testing.dart').readAsStringSync();
    final shown = RegExp(
      r'show([^;]+);',
    ).allMatches(source).expand((m) => m[1]!.split(',').map((s) => s.trim())).toSet();
    expect(shown, {
      'FakeBle', 'FakeErrorKind', 'FakeCall', 'FakeProfile', 'FakeMtuBehaviour', //
      'FakeScanThrottle', 'VirtualPeripheral', 'FakeBondOutcome', 'VirtualAdvertisement',
      'VirtualService', 'VirtualCharacteristic', 'VirtualDescriptor', 'VirtualAttError',
    });
    expect(RegExp('export ').allMatches(source), hasLength(2));
  });

  test('FakeErrorKind mirrors PlatformErrorCode one to one (ADR-0009)', () {
    expect(FakeErrorKind.values.map((k) => k.name), PlatformErrorCode.values.map((c) => c.name));
  });

  test('failNext / delayNext / setLatency accept exactly the BleHostApi method names', () {
    final fake = FakeBle.install();
    final methods = hostApiMethods();
    expect(methods, hasLength(36));
    for (final m in methods) {
      fake
        ..failNext(m, kind: FakeErrorKind.unknown, times: 0)
        ..delayNext(m, Duration.zero, times: 0)
        ..setLatency(m, Duration.zero);
    }
    for (final bad in ['scan', 'read', 'adapterStates']) {
      expect(() => fake.failNext(bad, kind: FakeErrorKind.busy), throwsArgumentError);
      expect(() => fake.delayNext(bad, Duration.zero), throwsArgumentError);
      expect(() => fake.setLatency(bad, Duration.zero), throwsArgumentError);
    }
  });

  group('failNext', () {
    test('fails the next [times] calls with the scripted details, then succeeds', () async {
      final fake = FakeBle.install()
        ..failNext(
          'getAdapterState',
          kind: FakeErrorKind.busy,
          nativeCode: 201,
          nativeName: 'ERROR_GATT_WRITE_REQUEST_BUSY',
          nativeDomain: 'status',
          times: 2,
        );
      for (var i = 0; i < 2; i++) {
        await expectLater(
          fake.getAdapterState(),
          throwsA(
            platformError(
              'busy',
              nativeCode: 201,
              domain: 'status',
              nativeName: 'ERROR_GATT_WRITE_REQUEST_BUSY',
            ),
          ),
        );
      }
      expect(await fake.getAdapterState(), PlatformAdapterState.poweredOn);
    });

    test('default domain: "gatt" on Android, "CBATTErrorDomain" on iOS', () async {
      var fake = FakeBle.install()..failNext('getCapabilities', kind: FakeErrorKind.gattError);
      await expectLater(fake.getCapabilities(), throwsPlatform('gattError', domain: 'gatt'));
      fake = FakeBle.install(profile: FakeProfile.ios18)
        ..failNext('getCapabilities', kind: FakeErrorKind.gattError, nativeCode: 3);
      await expectLater(
        fake.getCapabilities(),
        throwsPlatform('gattError', domain: 'CBATTErrorDomain', nativeCode: 3),
      );
    });

    test('permissions are carried; device limits the failure to that device', () async {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(id: 'a'))
        ..addPeripheral(peripheral(id: 'b'))
        ..failNext(
          'connect',
          kind: FakeErrorKind.permissionDenied,
          permissions: ['BLUETOOTH_CONNECT'],
          device: const DeviceId('b'),
        );
      final options = PlatformConnectOptions(autoConnect: false);
      await fake.connect('a', options);
      await expectLater(
        fake.connect('b', options),
        throwsPlatform('permissionDenied', permissions: ['BLUETOOTH_CONNECT']),
      );
    });
  });

  test('delayNext and setLatency delay completions on Timers (fake time)', () {
    fakeAsync((async) {
      final fake = FakeBle.install()
        ..setLatency('getAdapterState', const Duration(milliseconds: 100))
        ..delayNext('getAdapterState', const Duration(milliseconds: 50));
      final first = track(fake.getAdapterState());
      async.elapse(const Duration(milliseconds: 149));
      expect(first().done, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(first().done, isTrue);
      final second = track(fake.getAdapterState());
      async.elapse(const Duration(milliseconds: 99));
      expect(second().done, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(second().done, isTrue);
    });
  });

  test('delayNext on connect counts as connect latency; device-scoped', () {
    fakeAsync((async) {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(id: 'a'))
        ..addPeripheral(peripheral(id: 'b'))
        ..delayNext('connect', const Duration(seconds: 2), device: const DeviceId('b'));
      final options = PlatformConnectOptions(autoConnect: false);
      final a = track(fake.connect('a', options));
      final b = track(fake.connect('b', options));
      async.elapse(const Duration(seconds: 1));
      expect([a().done, b().done], [true, false]);
      async.elapse(const Duration(seconds: 1));
      expect(b().done, isTrue);
    });
  });

  test('calls records operation, arguments and the install clock; clearCalls forgets', () {
    fakeAsync((async) {
      final fake = FakeBle.install(now: () => async.getClock(DateTime.utc(2026)).now());
      async.elapse(const Duration(seconds: 5));
      track(fake.checkPermissions(const [PlatformRole.central], true));
      expect(fake.calls.single.operation, 'checkPermissions');
      expect(fake.calls.single.arguments, [
        [PlatformRole.central],
        true,
      ]);
      expect(fake.calls.single.at, DateTime.utc(2026, 1, 1, 0, 0, 5));
      fake.clearCalls();
      expect(fake.calls, isEmpty);
    });
  });

  test('fake delays and core time both follow fake_async with the recipe clock', () {
    fakeAsync((async) {
      FakeBle.install(
        now: () => async.getClock(DateTime(2026)).now(),
      ).setLatency('requestEnable', const Duration(seconds: 3));
      final enable = track(BlePlatform.instance.requestEnable());
      // A core timeout racing the fake latency, both on fake time.
      final timedOut = track(
        withTimeout(
          BlePlatform.instance.requestEnable(),
          const Duration(seconds: 2),
          () =>
              const BleTimeout(operation: BleTimeoutOperation.connect, after: Duration(seconds: 2)),
        ),
      );
      async.elapse(const Duration(seconds: 2));
      expect(timedOut().error, isA<BleTimeout>());
      expect(enable().done, isFalse);
      expect(CoreClock.now(), DateTime(2026, 1, 1, 0, 0, 2));
      async.elapse(const Duration(seconds: 1));
      expect(enable().value, isTrue);
    });
  });
}
