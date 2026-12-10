// ignore_for_file: implementation_imports
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/clock.dart';
import 'package:one_ble_connect/src/core/random.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'support.dart';

const central = [PlatformRole.central];
const both = [PlatformRole.central, PlatformRole.peripheral];

void main() {
  tearDown(FakeBle.uninstall);

  group('install / uninstall', () {
    test('registers the fake and hands clock and random to the core', () {
      final before = BlePlatform.instance;
      final random = Random(1);
      final fake = FakeBle.install(now: () => DateTime.utc(2026), random: random);
      expect(BlePlatform.instance, same(fake));
      expect(fake.profile, same(FakeProfile.android34));
      expect(CoreClock.now(), DateTime.utc(2026));
      expect(CoreRandom.instance, same(random));
      FakeBle.uninstall();
      expect(BlePlatform.instance, same(before));
      expect(CoreClock.now().year, greaterThan(2025));
      expect(CoreClock.now(), isNot(DateTime.utc(2026)));
      expect(CoreRandom.instance, isNot(same(random)));
    });

    test('installing twice replaces the first fake; uninstall restores the original', () {
      final before = BlePlatform.instance;
      FakeBle.install();
      final second = FakeBle.install(profile: FakeProfile.ios18);
      expect(BlePlatform.instance, same(second));
      FakeBle.uninstall();
      expect(BlePlatform.instance, same(before));
      FakeBle.uninstall(); // no-op
    });

    test('uninstall closes the event streams and every link', () async {
      final fake = FakeBle.install();
      final p = peripheral();
      await connectAndDiscover(fake, p);
      var done = false;
      fake.connectionEvents.listen(null, onDone: () => done = true);
      FakeBle.uninstall();
      await settle();
      expect(done, isTrue);
      expect(p.connected, isFalse);
    });
  });

  test('initialize closes links, scans and pending connects without events (B-LC-3)', () async {
    final fake = FakeBle.install();
    final p = peripheral();
    await connectAndDiscover(fake, p);
    final pending = track(fake.connect('absent', PlatformConnectOptions(autoConnect: false)));
    final events = collect(fake.connectionEvents);
    await fake.initialize();
    await settle();
    expect(p.connected, isFalse);
    expect(events, isEmpty);
    expect(pending().error, platformError('cancelled'));
    expect(fake.calls.map((c) => c.operation), contains('initialize'));
  });

  group('adapter state', () {
    test('getAdapterState and nativeAdapterState; changes are emitted once', () async {
      final fake = FakeBle.install();
      expect(await fake.getAdapterState(), PlatformAdapterState.poweredOn);
      final states = collect(fake.adapterStates);
      fake
        ..nativeAdapterState = AdapterState.turningOff
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOff;
      await settle();
      expect(states, [PlatformAdapterState.turningOff, PlatformAdapterState.poweredOff]);
      expect(await fake.getAdapterState(), PlatformAdapterState.poweredOff);
    });

    test('leaving poweredOn drops links and fails scans and connects with poweredOff', () async {
      final fake = FakeBle.install();
      final p = peripheral();
      await connectAndDiscover(fake, p);
      final events = collect(fake.connectionEvents);
      fake.nativeAdapterState = AdapterState.poweredOff;
      await settle();
      expect(p.connected, isFalse);
      expect(events.single.state, PlatformConnectionState.disconnected);
      expect(events.single.error?.nativeCode, 0x16);
      await expectLater(
        fake.connect('p1', PlatformConnectOptions(autoConnect: false)),
        throwsPlatform('poweredOff'),
      );
      await expectLater(fake.startScan(1, const [], scanSettings()), throwsPlatform('poweredOff'));
    });

    test('simulateIosResetting emits unknown, then the given state', () {
      fakeAsync((async) {
        final fake = FakeBle.install(profile: FakeProfile.ios18);
        final states = collect(fake.adapterStates);
        fake.simulateIosResetting(then: AdapterState.poweredOff);
        async.flushMicrotasks();
        expect(states, [PlatformAdapterState.unknown]);
        async.elapse(const Duration(milliseconds: 99));
        expect(states, [PlatformAdapterState.unknown]);
        async.elapse(const Duration(milliseconds: 1));
        expect(states, [PlatformAdapterState.unknown, PlatformAdapterState.poweredOff]);
      });
    });

    test('simulateIosResetting on Android → StateError', () {
      final fake = FakeBle.install();
      expect(fake.simulateIosResetting, throwsStateError);
    });
  });

  test('getCapabilities reports the current profile', () async {
    final fake = FakeBle.install(profile: FakeProfile.android30);
    var caps = await fake.getCapabilities();
    expect(caps.osVersion, 'android 30');
    expect(caps.servicesChangedEvent, isFalse);
    fake.profile = FakeProfile.ios18.copyWith(capabilities: {'maxConnections': 4});
    caps = await fake.getCapabilities();
    expect(caps.osVersion, 'ios 18.0');
    expect(caps.mtuRequest, isFalse);
    expect(caps.maxConnections, 4);
  });

  group('permissions', () {
    test('default: all granted, names per profile', () async {
      Future<Map<String, PlatformPermissionState>> details(
        FakeProfile p,
        List<PlatformRole> roles, {
        bool location = false,
      }) async {
        final fake = FakeBle.install(profile: p);
        final s = await fake.checkPermissions(roles, location);
        expect(s.overall, PlatformReadiness.ready);
        return s.details;
      }

      expect((await details(FakeProfile.android34, central)).keys, [
        'BLUETOOTH_SCAN',
        'BLUETOOTH_CONNECT',
      ]);
      expect((await details(FakeProfile.android34, both, location: true)).keys, [
        'BLUETOOTH_SCAN',
        'BLUETOOTH_CONNECT',
        'BLUETOOTH_ADVERTISE',
        'ACCESS_FINE_LOCATION',
      ]);
      expect((await details(FakeProfile.android30, central)).keys, ['ACCESS_FINE_LOCATION']);
      expect((await details(FakeProfile.ios17, both)).keys, ['CBManagerAuthorization']);
      expect(
        (await details(FakeProfile.android31, central)).values,
        everyElement(PlatformPermissionState.granted),
      );
    });

    test('setPermission drives check; afterRequest drives request', () async {
      final fake = FakeBle.install()
        ..setPermission(
          'BLUETOOTH_SCAN',
          BlePermissionState.notDetermined,
          afterRequest: BlePermissionState.granted,
        )
        ..setPermission(
          'BLUETOOTH_CONNECT',
          BlePermissionState.denied,
          afterRequest: BlePermissionState.permanentlyDenied,
        );
      final checked = await fake.checkPermissions(central, false);
      expect(checked.overall, PlatformReadiness.permissionDenied);
      expect(checked.details['BLUETOOTH_SCAN'], PlatformPermissionState.notDetermined);
      final requested = await fake.requestPermissions(central, false);
      expect(requested.overall, PlatformReadiness.permissionPermanentlyDenied);
      expect(requested.details, {
        'BLUETOOTH_SCAN': PlatformPermissionState.granted,
        'BLUETOOTH_CONNECT': PlatformPermissionState.permanentlyDenied,
      });
    });

    test('a denied permission fails the native call that needs it', () async {
      final fake = FakeBle.install()..setPermission('BLUETOOTH_SCAN', BlePermissionState.denied);
      await expectLater(
        fake.startScan(1, const [], scanSettings()),
        throwsPlatform('permissionDenied', permissions: ['BLUETOOTH_SCAN']),
      );
      fake.setPermission('BLUETOOTH_CONNECT', BlePermissionState.denied);
      await expectLater(
        fake.connect('p1', PlatformConnectOptions(autoConnect: false)),
        throwsPlatform('permissionDenied', permissions: ['BLUETOOTH_CONNECT']),
      );
    });

    test('a name the profile does not have → ArgumentError', () {
      final fake = FakeBle.install(profile: FakeProfile.android30);
      expect(
        () => fake.setPermission('BLUETOOTH_SCAN', BlePermissionState.denied),
        throwsArgumentError,
      );
      fake.profile = FakeProfile.ios18;
      expect(
        () => fake.setPermission('ACCESS_FINE_LOCATION', BlePermissionState.denied),
        throwsArgumentError,
      );
    });

    test('misconfiguration → overall misconfigured with the fix text', () async {
      final fake = FakeBle.install()..misconfiguration = 'add BLUETOOTH_SCAN to the manifest';
      for (final s in [
        await fake.checkPermissions(central, false),
        await fake.requestPermissions(central, false),
      ]) {
        expect(s.overall, PlatformReadiness.misconfigured);
        expect(s.misconfiguration, 'add BLUETOOTH_SCAN to the manifest');
      }
    });

    test('location services: Android ≤ 30 always, 31+ only with scanForLocation', () async {
      var fake = FakeBle.install(profile: FakeProfile.android30)..locationServicesOn = false;
      expect(
        (await fake.checkPermissions(central, false)).overall,
        PlatformReadiness.locationServicesOff,
      );
      fake = FakeBle.install(profile: FakeProfile.android34)..locationServicesOn = false;
      expect((await fake.checkPermissions(central, false)).overall, PlatformReadiness.ready);
      expect(
        (await fake.checkPermissions(central, true)).overall,
        PlatformReadiness.locationServicesOff,
      );
      fake = FakeBle.install(profile: FakeProfile.ios18)..locationServicesOn = false;
      expect((await fake.checkPermissions(central, true)).overall, PlatformReadiness.ready);
    });
  });

  group('requestEnable', () {
    test('accepted: turns the radio on', () async {
      final fake = FakeBle.install()..nativeAdapterState = AdapterState.poweredOff;
      final states = collect(fake.adapterStates);
      expect(await fake.requestEnable(), isTrue);
      await settle();
      expect(states, [PlatformAdapterState.turningOn, PlatformAdapterState.poweredOn]);
      expect(await fake.requestEnable(), isTrue);
    });

    test('declined: false, radio stays off', () async {
      final fake = FakeBle.install()
        ..nativeAdapterState = AdapterState.poweredOff
        ..enableRequestAccepted = false;
      expect(await fake.requestEnable(), isFalse);
      expect(fake.nativeAdapterState, AdapterState.poweredOff);
    });

    test('iOS → notSupported', () async {
      final fake = FakeBle.install(profile: FakeProfile.ios18);
      await expectLater(fake.requestEnable(), throwsPlatform('notSupported'));
    });
  });

  test('openSettings is recorded', () async {
    final fake = FakeBle.install();
    await fake.openSettings(PlatformSettingsPage.location);
    expect(fake.calls.last.operation, 'openSettings');
    expect(fake.calls.last.arguments, [PlatformSettingsPage.location]);
  });

  test('setNativeLogLevel 0 (trace) logs every native call on nativeLogs', () async {
    final fake = FakeBle.install();
    final logs = collect(fake.nativeLogs);
    await fake.getAdapterState();
    await fake.setNativeLogLevel(0);
    await fake.getMtu('x').catchError((_) => 0);
    await settle();
    expect(logs.map((l) => l.message), ['getMtu[x]']);
    expect(logs.single.level, 0);
    expect(logs.single.deviceId, 'x');
  });
}
