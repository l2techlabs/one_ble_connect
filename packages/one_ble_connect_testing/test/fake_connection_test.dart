import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'support.dart';

final PlatformConnectOptions direct = PlatformConnectOptions(autoConnect: false);

List<(String, PlatformConnectionState, int?)> states(List<PlatformConnectionEvent> events) => [
  for (final e in events) (e.deviceId, e.state, e.error?.nativeCode),
];

void main() {
  tearDown(FakeBle.uninstall);

  group('connect / disconnect', () {
    test('connecting → connected; disconnect → disconnecting → disconnected', () async {
      final fake = FakeBle.install();
      final p = peripheral();
      fake.addPeripheral(p);
      final events = collect(fake.connectionEvents);
      await fake.connect('p1', direct);
      expect(p.connected, isTrue);
      await fake.connect('p1', direct); // already connected: completes
      await fake.disconnect('p1');
      await fake.disconnect('p1'); // idempotent
      await settle();
      expect(p.connected, isFalse);
      expect(states(events), [
        ('p1', PlatformConnectionState.connecting, null),
        ('p1', PlatformConnectionState.connected, null),
        ('p1', PlatformConnectionState.disconnecting, null),
        ('p1', PlatformConnectionState.disconnected, null),
      ]);
    });

    test('absent / not advertising / non-connectable: pending until cancelled', () async {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(id: 'quiet')..advertising = false)
        ..addPeripheral(
          peripheral(id: 'nc', advertisement: const VirtualAdvertisement(connectable: false)),
        );
      for (final id in ['absent', 'quiet', 'nc']) {
        final events = collect(fake.connectionEvents);
        final attempt = track(fake.connect(id, direct));
        await settle();
        expect(attempt().done, isFalse, reason: id);
        await fake.disconnect(id);
        await settle();
        expect(attempt().error, platformError('cancelled'), reason: id);
        expect(states(events).last, (id, PlatformConnectionState.disconnected, null));
      }
    });

    test('a pending connect completes when the peripheral shows up', () async {
      final fake = FakeBle.install();
      final p = peripheral()..advertising = false;
      final attempt = track(fake.connect('p1', direct));
      fake.addPeripheral(p);
      await settle();
      expect(attempt().done, isFalse);
      p.advertising = true;
      await settle();
      expect(attempt().done, isTrue);
      expect(attempt().error, isNull);
      expect(p.connected, isTrue);
    });

    test('concurrent connects share one attempt', () async {
      final fake = FakeBle.install();
      final a = track(fake.connect('p1', direct));
      final b = track(fake.connect('p1', direct));
      fake.addPeripheral(peripheral());
      await settle();
      expect([a().done, b().done], [true, true]);
    });

    test('failNext connect: error, then disconnected carrying the same details', () async {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral())
        ..failNext(
          'connect',
          kind: FakeErrorKind.connectionFailed,
          nativeCode: 133,
          nativeDomain: 'gattStack',
        );
      final events = collect(fake.connectionEvents);
      await expectLater(
        fake.connect('p1', direct),
        throwsPlatform('connectionFailed', nativeCode: 133, domain: 'gattStack'),
      );
      await settle();
      expect(states(events), [
        ('p1', PlatformConnectionState.connecting, null),
        ('p1', PlatformConnectionState.disconnected, 133),
      ]);
      await fake.connect('p1', direct); // only the next one failed
    });

    test('peer disconnect and removal: disconnected with the HCI reason', () async {
      final fake = FakeBle.install();
      final p = peripheral();
      await connectAndDiscover(fake, p);
      final events = collect(fake.connectionEvents);
      p.disconnect(reason: 0x08);
      await settle();
      expect(states(events), [('p1', PlatformConnectionState.disconnected, 0x08)]);
      expect(events.single.error!.nativeDomain, 'gattStack');
      await fake.connect('p1', direct);
      fake.removePeripheral(p.id);
      await settle();
      expect(states(events).last, ('p1', PlatformConnectionState.disconnected, 0x08));
      await expectLater(fake.getMtu('p1'), throwsPlatform('disconnected'));
    });

    test('iOS peer disconnect uses CBErrorDomain peripheralDisconnected', () async {
      final fake = FakeBle.install(profile: FakeProfile.ios18);
      final p = peripheral();
      await connectAndDiscover(fake, p);
      final events = collect(fake.connectionEvents);
      p.disconnect();
      await settle();
      expect(events.single.error!.nativeDomain, 'CBErrorDomain');
      // CoreBluetooth reports its own CBError, not the HCI reason (review B4).
      expect(events.single.error!.nativeCode, 7);
    });

    test('an operation in flight when the link drops fails disconnected', () {
      fakeAsync((async) {
        final fake = FakeBle.install();
        final p = peripheral();
        final services = track(connectAndDiscover(fake, p));
        async.elapse(Duration.zero);
        final handle = charHandle(services().value! as List<PlatformService>, chr);
        fake.delayNext('readCharacteristic', const Duration(seconds: 1));
        final read = track(fake.readCharacteristic('p1', handle));
        async.elapse(const Duration(milliseconds: 500));
        p.disconnect();
        async.elapse(const Duration(seconds: 1));
        expect(read().error, platformError('disconnected'));
      });
    });
  });

  group('system devices', () {
    test('systemConnectedDevices: Android lists every OS-connected device', () async {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(id: 'a')..systemConnected = true)
        ..addPeripheral(peripheral(id: 'b'));
      final list = await fake.systemConnectedDevices(const []);
      expect([for (final d in list) (d.deviceId, d.name)], [('a', 'gap-a')]);
    });

    test('systemConnectedDevices: iOS only with a matching service', () async {
      final fake = FakeBle.install(profile: FakeProfile.ios18)
        ..addPeripheral(peripheral(id: 'a')..systemConnected = true);
      expect(await fake.systemConnectedDevices(const []), isEmpty);
      expect((await fake.systemConnectedDevices([svc.value])).map((d) => d.deviceId), ['a']);
    });

    test('bondedDevices lists bonded peripherals; iOS → notSupported', () async {
      final fake = FakeBle.install()
        ..addPeripheral(peripheral(id: 'a')..bonded = true)
        ..addPeripheral(peripheral(id: 'b'));
      expect((await fake.bondedDevices()).map((d) => d.deviceId), ['a']);
      fake.profile = FakeProfile.ios18;
      await expectLater(fake.bondedDevices(), throwsPlatform('notSupported'));
    });

    test('knownDevices returns the added ones among the ids', () async {
      final fake = FakeBle.install()..addPeripheral(peripheral(id: 'a'));
      expect((await fake.knownDevices(['a', 'zzz'])).map((d) => d.deviceId), ['a']);
    });

    test('system connection events: iOS filtered by service or id; stop ends them', () async {
      final fake = FakeBle.install(profile: FakeProfile.ios13);
      final a = peripheral(id: 'a');
      final b = VirtualPeripheral(id: const DeviceId('b'));
      final c = VirtualPeripheral(id: const DeviceId('c'));
      fake
        ..addPeripheral(a)
        ..addPeripheral(b)
        ..addPeripheral(c);
      final events = collect(fake.systemConnectionEvents);
      await fake.startSystemConnectionEvents([svc.value], ['b']);
      a.systemConnected = true;
      b.systemConnected = true;
      c.systemConnected = true;
      a.systemConnected = false;
      await fake.stopSystemConnectionEvents();
      b.systemConnected = false;
      await settle();
      expect(
        [for (final e in events) (e.deviceId, e.connected)],
        [('a', true), ('b', true), ('a', false)],
      );
    });

    test('system connection events on Android → notSupported (no CDM association)', () async {
      final fake = FakeBle.install(profile: FakeProfile.android36);
      await expectLater(
        fake.startSystemConnectionEvents(const [], const []),
        throwsPlatform('notSupported'),
      );
    });
  });
}
