import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';
import 'package:one_ble_connect_testing/src/obc_conf.dart';

import 'support.dart';

final PlatformConnectOptions direct = PlatformConnectOptions(autoConnect: false);

/// Connects to the conformance peer in fake time; returns its discovered services.
List<PlatformService> connectPeer(FakeBle fake, FakeAsync async, VirtualPeripheral p) {
  final services = track(connectAndDiscover(fake, p));
  async.elapse(Duration.zero);
  return services().value! as List<PlatformService>;
}

void command(FakeBle fake, FakeAsync async, VirtualPeripheral p, int handle, List<int> bytes) {
  final done = track(
    fake.writeCharacteristic(
      p.id.value,
      handle,
      Uint8List.fromList(bytes),
      PlatformWriteType.withResponse,
    ),
  );
  async.elapse(Duration.zero);
  expect(done().error, isNull);
}

void main() {
  tearDown(FakeBle.uninstall);

  group('B1: an operation in flight when the link drops fails disconnected', () {
    final ops =
        <String, Future<Object?> Function(FakeBle, VirtualPeripheral, List<PlatformService>)>{
          'writeCharacteristic': (f, p, s) => f.writeCharacteristic(
            p.id.value,
            charHandle(s, ObcConf.echo),
            Uint8List.fromList([1]),
            PlatformWriteType.withResponse,
          ),
          'setNotifyMode': (f, p, s) => f.setNotifyMode(
            p.id.value,
            charHandle(s, ObcConf.notifyIndicate),
            PlatformNotifyMode.notify,
          ),
          'readDescriptor': (f, p, s) => f.readDescriptor(
            p.id.value,
            s.first.characteristics
                .firstWhere((c) => c.uuid == ObcConf.echo.value)
                .descriptors[0]
                .handle,
          ),
          'writeDescriptor': (f, p, s) => f.writeDescriptor(
            p.id.value,
            s.first.characteristics
                .firstWhere((c) => c.uuid == ObcConf.echo.value)
                .descriptors[1]
                .handle,
            Uint8List.fromList([1]),
          ),
        };
    for (final MapEntry(key: name, value: op) in ops.entries) {
      test('$name delayed at the peer', () {
        fakeAsync((async) {
          final fake = FakeBle.install();
          final p = VirtualPeripheral.conformancePeer();
          final services = connectPeer(fake, async, p);
          // The peer delays its next response by 1 s (control point), then drops mid-flight.
          command(fake, async, p, charHandle(services, ObcConf.controlPoint), [
            ObcConf.cmdDelayNext,
            0xe8,
            0x03,
          ]);
          final result = track(op(fake, p, services));
          async.elapse(const Duration(milliseconds: 500));
          p.disconnect();
          async.flushMicrotasks();
          expect(result().error, platformError('disconnected'), reason: name);
          async.elapse(const Duration(seconds: 2));
        });
      });
    }
  });

  test('B2: a write without response does not consume rejectNext', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = connectPeer(fake, async, p);
      command(fake, async, p, charHandle(services, ObcConf.controlPoint), [
        ObcConf.cmdRejectNext,
        0x80,
      ]);
      track(
        fake.writeCharacteristic(
          p.id.value,
          charHandle(services, ObcConf.sink),
          Uint8List.fromList([1]),
          PlatformWriteType.withoutResponse,
        ),
      );
      async.elapse(Duration.zero);
      final read = track(fake.readCharacteristic(p.id.value, charHandle(services, ObcConf.echo)));
      async.elapse(Duration.zero);
      expect(read().error, platformError('gattError', nativeCode: 0x80));
    });
  });

  group('B3: rejected connections are doomed links', () {
    for (final profile in [FakeProfile.android34, FakeProfile.ios18]) {
      test('ops wait for the drop and fail disconnected; no iOS MTU (${profile.osVersion})', () {
        fakeAsync((async) {
          final fake = FakeBle.install(profile: profile);
          final p = VirtualPeripheral.conformancePeer();
          final services = connectPeer(fake, async, p);
          command(fake, async, p, charHandle(services, ObcConf.controlPoint), [
            ObcConf.cmdRejectConnections,
            1,
          ]);
          track(fake.disconnect(p.id.value));
          async.flushMicrotasks();
          final gatt = collect(fake.gattEvents);
          final connected = track(fake.connect(p.id.value, direct));
          async.flushMicrotasks();
          async.elapse(Duration.zero);
          expect(connected().done, isTrue);
          final discover = track(fake.discoverServices(p.id.value));
          final mtu = track(fake.requestMtu(p.id.value, 517));
          async.elapse(Duration.zero);
          expect([discover().done, mtu().done], [false, false]);
          async.elapse(const Duration(milliseconds: 100));
          expect(discover().error, platformError('disconnected'));
          expect(mtu().error, platformError('disconnected'));
          expect(gatt, isEmpty, reason: 'no automatic MTU on a doomed link');
        });
      });
    }
  });

  test('a drop reports `disconnected` before failing the operation in flight (bridge order)', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = connectPeer(fake, async, p);
      command(fake, async, p, charHandle(services, ObcConf.controlPoint), [
        ObcConf.cmdRejectConnections,
        1,
      ]);
      track(fake.disconnect(p.id.value));
      async.elapse(Duration.zero);
      final order = <String>[];
      fake.connectionEvents.listen((e) => order.add('event ${e.state.name}'));
      track(fake.connect(p.id.value, direct));
      async.elapse(Duration.zero);
      unawaited(
        fake.requestMtu(p.id.value, 517).then<void>((_) {}, onError: (_) => order.add('reply')),
      );
      async.elapse(const Duration(milliseconds: 100));
      expect(order, ['event connecting', 'event connected', 'event disconnected', 'reply']);
    });
  });

  group('B4: peer drops on iOS', () {
    for (final (reason, code, name) in [
      (0x13, 7, 'CBErrorPeripheralDisconnected'),
      (0x08, 6, 'CBErrorConnectionTimeout'),
    ]) {
      test('HCI $reason → CBErrorDomain $code', () async {
        final fake = FakeBle.install(profile: FakeProfile.ios18);
        final p = peripheral();
        await connectAndDiscover(fake, p);
        final events = collect(fake.connectionEvents);
        p.disconnect(reason: reason);
        await settle();
        final e = events.single.error!;
        expect(
          [e.code, e.nativeDomain, e.nativeCode, e.nativeName],
          [PlatformErrorCode.disconnected, 'CBErrorDomain', code, name],
        );
      });
    }
  });

  test('B5: services changed re-issues every handle; old handles fail notFound', () async {
    final fake = FakeBle.install();
    final p = peripheral();
    final before = await connectAndDiscover(fake, p);
    final old = charHandle(before, chr);
    p.setServices([...p.services]); // same attributes, database "changed"
    await expectLater(fake.readCharacteristic('p1', old), throwsPlatform('notFound'));
    final after = await fake.discoverServices('p1');
    final fresh = charHandle(after, chr);
    expect(fresh, isNot(old));
    final oldHandles = {
      for (final s in before) ...[s.handle, for (final c in s.characteristics) c.handle],
    };
    final newHandles = {
      for (final s in after) ...[s.handle, for (final c in s.characteristics) c.handle],
    };
    expect(oldHandles.intersection(newHandles), isEmpty);
    expect(await fake.readCharacteristic('p1', fresh), [1, 2, 3]);
  });

  test('B6: write without response longer than mtu − 3 → invalidArgument', () async {
    final fake = FakeBle.install();
    final p = peripheral(
      characteristics: [
        VirtualCharacteristic(
          uuid: chr,
          properties: const CharacteristicProperties(writeWithoutResponse: true),
        ),
      ],
    );
    final h = charHandle(await connectAndDiscover(fake, p), chr);
    await fake.writeCharacteristic('p1', h, Uint8List(20), PlatformWriteType.withoutResponse);
    await expectLater(
      fake.writeCharacteristic('p1', h, Uint8List(21), PlatformWriteType.withoutResponse),
      throwsPlatform('invalidArgument'),
    );
  });

  group('B8: the notify counter timer is cancelled', () {
    for (final how in ['uninstall', 'initialize']) {
      test('by $how', () {
        fakeAsync((async) {
          final fake = FakeBle.install();
          final p = VirtualPeripheral.conformancePeer();
          final services = connectPeer(fake, async, p);
          command(fake, async, p, charHandle(services, ObcConf.controlPoint), [
            ObcConf.cmdNotifyPeriod,
            100,
            0,
          ]);
          track(
            fake.setNotifyMode(
              p.id.value,
              charHandle(services, ObcConf.notifyCounter),
              PlatformNotifyMode.notify,
            ),
          );
          async.elapse(const Duration(milliseconds: 250));
          expect(async.periodicTimerCount, 1);
          if (how == 'uninstall') {
            FakeBle.uninstall();
          } else {
            track(fake.initialize());
          }
          async.flushMicrotasks();
          expect(async.periodicTimerCount, 0);
        });
      });
    }
  });
}
