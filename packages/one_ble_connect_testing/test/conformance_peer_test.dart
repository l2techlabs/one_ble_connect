import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';
import 'package:one_ble_connect_testing/src/obc_conf.dart';

import 'support.dart';

/// A connected, discovered conformance peer.
final class Peer {
  Peer._(this.fake, this.p, this.services);

  static Future<Peer> connect({FakeProfile? profile}) async {
    final fake = FakeBle.install(profile: profile);
    final p = VirtualPeripheral.conformancePeer();
    return Peer._(fake, p, await connectAndDiscover(fake, p));
  }

  final FakeBle fake;
  final VirtualPeripheral p;
  List<PlatformService> services;

  String get id => p.id.value;
  PlatformService get obc => services.firstWhere((s) => s.uuid == ObcConf.service.value);
  List<PlatformCharacteristic> chars(BleUuid uuid) =>
      obc.characteristics.where((c) => c.uuid == uuid.value).toList();
  int h(BleUuid uuid) => chars(uuid).single.handle;

  Future<Uint8List> read(BleUuid uuid) => fake.readCharacteristic(id, h(uuid));
  Future<void> write(BleUuid uuid, List<int> v, {bool response = true}) => fake.writeCharacteristic(
    id,
    h(uuid),
    Uint8List.fromList(v),
    response ? PlatformWriteType.withResponse : PlatformWriteType.withoutResponse,
  );
  Future<void> command(List<int> v) => write(ObcConf.controlPoint, v);
}

const int pRead = 0x02, pWriteNoResp = 0x04, pWrite = 0x08, pNotify = 0x10, pIndicate = 0x20;

/// conformance.md "Peer" (and PLAN Appendix C), one row per listed requirement.
final List<(String, Future<void> Function(Peer))> peerList = [
  (
    'Appendix C: service OBC-CONF (primary)',
    (peer) async {
      expect(peer.obc.isPrimary, isTrue);
    },
  ),
  (
    'Appendix C: static read value (known bytes)',
    (peer) async {
      expect(peer.chars(ObcConf.staticRead).single.properties, pRead);
      expect(await peer.read(ObcConf.staticRead), ObcConf.staticValue);
    },
  ),
  (
    'Appendix C: read/write echo characteristic',
    (peer) async {
      await peer.write(ObcConf.echo, [1, 2, 3]);
      expect(await peer.read(ObcConf.echo), [1, 2, 3]);
    },
  ),
  (
    'Appendix C: 512-byte value for long reads and writes',
    (peer) async {
      expect(await peer.read(ObcConf.longValue), List.generate(512, (i) => i & 0xff));
      await peer.write(ObcConf.longValue, List.filled(512, 7));
      expect(await peer.read(ObcConf.longValue), List.filled(512, 7));
    },
  ),
  (
    'Appendix C: write-without-response sink with a counter',
    (peer) async {
      expect(peer.chars(ObcConf.sink).single.properties, pWriteNoResp);
      await peer.write(ObcConf.sink, [1, 2, 3], response: false);
      await peer.write(ObcConf.sink, [4], response: false);
      expect(await peer.read(ObcConf.sinkCounter), [2, 0, 0, 0, 4, 0, 0, 0]);
    },
  ),
  (
    'Appendix C: notify counter (rate set on the control point, see timing test)',
    (peer) async {
      expect(peer.chars(ObcConf.notifyCounter).single.properties, pRead | pNotify);
    },
  ),
  (
    'Appendix C + item 8: indicate-only characteristic',
    (peer) async {
      expect(peer.chars(ObcConf.indicate).single.properties, pRead | pWrite | pIndicate);
    },
  ),
  (
    'item 8: characteristic supporting both notify and indicate',
    (peer) async {
      expect(
        peer.chars(ObcConf.notifyIndicate).single.properties,
        pRead | pWrite | pNotify | pIndicate,
      );
    },
  ),
  (
    'Appendix C: encrypted characteristic that requires bonding',
    (peer) async {
      await expectLater(
        peer.read(ObcConf.encrypted),
        throwsPlatform('gattError', nativeCode: 0x05),
      );
      peer.p.bonded = true;
      expect(await peer.read(ObcConf.encrypted), isNotEmpty);
    },
  ),
  (
    'Appendix C + item 2: readable descriptors and a writable user descriptor',
    (peer) async {
      final ds = peer.chars(ObcConf.echo).single.descriptors;
      expect(ds.map((d) => d.uuid), [
        BleUuid.short(0x2901).value,
        ObcConf.writableDescriptor.value,
      ]);
      expect(await peer.fake.readDescriptor(peer.id, ds[0].handle), 'Echo'.codeUnits);
      await expectLater(
        peer.fake.writeDescriptor(peer.id, ds[0].handle, Uint8List.fromList([1])),
        throwsPlatform('gattError', nativeCode: 0x03),
      );
      await peer.fake.writeDescriptor(peer.id, ds[1].handle, Uint8List.fromList([5]));
      expect(await peer.fake.readDescriptor(peer.id, ds[1].handle), [5]);
    },
  ),
  (
    'item 1: two characteristics with the same UUID',
    (peer) async {
      final same = peer.chars(ObcConf.sameUuid);
      expect(same, hasLength(2));
      expect(await peer.fake.readCharacteristic(peer.id, same[0].handle), [1]);
      expect(await peer.fake.readCharacteristic(peer.id, same[1].handle), [2]);
    },
  ),
  (
    'item 1: one included service',
    (peer) async {
      final included = peer.services.where(
        (s) => peer.obc.includedServiceHandles.contains(s.handle),
      );
      expect(included.single.uuid, ObcConf.includedService.value);
      expect(included.single.isPrimary, isFalse);
    },
  ),
  (
    'Appendix C: control point',
    (peer) async {
      expect(peer.chars(ObcConf.controlPoint).single.properties, pWrite);
      await expectLater(peer.command([0x7f]), throwsPlatform('gattError', nativeCode: 0x80));
      await expectLater(peer.command([]), throwsPlatform('gattError', nativeCode: 0x0d));
      await expectLater(
        peer.command([ObcConf.cmdDisconnect]),
        throwsPlatform('gattError', nativeCode: 0x0d),
      );
    },
  ),
  (
    'item 3: disconnect now with a chosen HCI reason',
    (peer) async {
      final events = collect(peer.fake.connectionEvents);
      await peer.command([ObcConf.cmdDisconnect, 0x16]);
      await settle();
      expect(events.single.error!.nativeCode, 0x16);
      expect(peer.p.connected, isFalse);
    },
  ),
  (
    'item 3: reject the next request with a chosen ATT error',
    (peer) async {
      await peer.command([ObcConf.cmdRejectNext, 0x80]);
      await expectLater(peer.read(ObcConf.echo), throwsPlatform('gattError', nativeCode: 0x80));
      await peer.read(ObcConf.echo);
    },
  ),
  (
    'item 3: add / remove a service (services changed)',
    (peer) async {
      final gatt = collect(peer.fake.gattEvents);
      await peer.command([ObcConf.cmdAddService]);
      await settle();
      peer.services = await peer.fake.discoverServices(peer.id);
      expect(peer.services.map((s) => s.uuid), contains(ObcConf.extraService.value));
      await peer.command([ObcConf.cmdRemoveService]);
      await settle();
      peer.services = await peer.fake.discoverServices(peer.id);
      expect(peer.services.map((s) => s.uuid), isNot(contains(ObcConf.extraService.value)));
      expect(gatt.map((e) => e.kind), [
        PlatformGattEventKind.servicesChanged,
        PlatformGattEventKind.servicesChanged,
      ]);
    },
  ),
  (
    'item 3: send a notification while a read is pending',
    (peer) async {
      await peer.fake.setNotifyMode(
        peer.id,
        peer.h(ObcConf.notifyIndicate),
        PlatformNotifyMode.notify,
      );
      await peer.write(ObcConf.notifyIndicate, [9]);
      await settle();
      final gatt = collect(peer.fake.gattEvents);
      await peer.command([ObcConf.cmdNotifyDuringRead]);
      expect(await peer.read(ObcConf.notifyIndicate), [9]);
      await settle();
      expect(gatt.map((e) => e.value), [
        [9],
      ]);
    },
  ),
  ('items 4, 5 and 3 "restart advertising": see the advertisement tests', (peer) async {}),
];

void main() {
  tearDown(FakeBle.uninstall);

  group('conformancePeer mirrors conformance.md "Peer"', () {
    for (final (item, check) in peerList) {
      test(item, () async => check(await Peer.connect()));
    }
  });

  test('every OBC-CONF characteristic is covered by the table', () async {
    final peer = await Peer.connect();
    final listed = {
      ObcConf.staticRead, ObcConf.echo, ObcConf.longValue, ObcConf.sink, ObcConf.sinkCounter, //
      ObcConf.notifyCounter, ObcConf.indicate, ObcConf.notifyIndicate, ObcConf.encrypted,
      ObcConf.sameUuid, ObcConf.controlPoint,
    }.map((u) => u.value);
    expect(peer.obc.characteristics.map((c) => c.uuid).toSet(), listed.toSet());
    expect(peer.obc.characteristics, hasLength(12));
    expect(peer.services, hasLength(2));
  });

  test('the default id, and several peers side by side (item 6)', () async {
    final fake = FakeBle.install();
    expect(VirtualPeripheral.conformancePeer().id, const DeviceId('fake-obc-conf'));
    for (final id in ['a', 'b', 'c']) {
      final p = VirtualPeripheral.conformancePeer(id: DeviceId(id));
      await connectAndDiscover(fake, p);
    }
    expect(fake.peripherals.where((p) => p.connected), hasLength(3));
  });

  test('item 4 and 5: advertisement payload, public address, legacy and connectable', () {
    fakeAsync((async) {
      final fake = FakeBle.install()..addPeripheral(VirtualPeripheral.conformancePeer());
      final events = collect(fake.scanEvents);
      track(fake.startScan(1, const [], scanSettings()));
      async.elapse(Duration.zero);
      final r = events.single.result!;
      final adv = VirtualPeripheral.conformancePeer().advertisement;
      expect(adv.address, ObcConf.address);
      expect([adv.connectable, adv.extended], [true, false]);
      expect(r.serviceUuids, [ObcConf.service.value]);
      expect(r.manufacturerData[0xffff], [1, 2]);
      expect(r.txPowerLevel, isNotNull);
      expect(r.localName, 'OBC-CONF');
      expect(r.serviceData[BleUuid.short(0xfff0).value], [0xaa, 0xbb]);
      expect(r.solicitedServiceUuids, [BleUuid.short(0xfff1).value]);
      // Advertising data and scan response each fit a 31-byte legacy PDU.
      final advData = encodeAdvertisingData(
        serviceUuids: [ObcConf.service],
        manufacturerData: const {
          0xffff: [1, 2],
        },
        txPowerLevel: 0,
      );
      expect(advData.length, lessThanOrEqualTo(31));
      expect(r.rawBytes!.length - advData.length, lessThanOrEqualTo(31));
      expect(r.rawBytes!.sublist(0, advData.length), advData);
    });
  });

  test('item 3: restart advertising with different data; variant 2 is extended', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = track(connectAndDiscover(fake, p));
      async.elapse(Duration.zero);
      final cp = charHandle(services().value! as List<PlatformService>, ObcConf.controlPoint);
      void command(List<int> v) {
        track(
          fake.writeCharacteristic(
            p.id.value,
            cp,
            Uint8List.fromList(v),
            PlatformWriteType.withResponse,
          ),
        );
        async.elapse(Duration.zero);
      }

      command([ObcConf.cmdRestartAdvertising, 1]);
      final events = collect(fake.scanEvents);
      track(fake.startScan(1, const [], scanSettings()));
      async.elapse(Duration.zero);
      expect(events.last.result!.manufacturerData[0xffff], [3, 4]);
      command([ObcConf.cmdRestartAdvertising, 2]);
      expect(p.advertisement.extended, isTrue);
      command([ObcConf.cmdRestartAdvertising, 0]);
      expect(p.advertisement.advertisingData.manufacturerData[0xffff], [1, 2]);
    });
  });

  test('item 3: delay the next response', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = track(connectAndDiscover(fake, p));
      async.elapse(Duration.zero);
      final list = services().value! as List<PlatformService>;
      track(
        fake.writeCharacteristic(
          p.id.value,
          charHandle(list, ObcConf.controlPoint),
          Uint8List.fromList([ObcConf.cmdDelayNext, 0xe8, 0x03]), // 1000 ms
          PlatformWriteType.withResponse,
        ),
      );
      async.flushMicrotasks();
      final read = track(fake.readCharacteristic(p.id.value, charHandle(list, ObcConf.echo)));
      async.elapse(const Duration(milliseconds: 999));
      expect(read().done, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(read().done, isTrue);
    });
  });

  test('item 3: reject connections (link up, then HCI 0x13 within 100 ms)', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = track(connectAndDiscover(fake, p));
      async.elapse(Duration.zero);
      track(
        fake.writeCharacteristic(
          p.id.value,
          charHandle(services().value! as List<PlatformService>, ObcConf.controlPoint),
          Uint8List.fromList([ObcConf.cmdRejectConnections, 1]),
          PlatformWriteType.withResponse,
        ),
      );
      async.flushMicrotasks();
      track(fake.disconnect(p.id.value));
      async.flushMicrotasks();
      final events = collect(fake.connectionEvents);
      final attempt = track(fake.connect(p.id.value, PlatformConnectOptions(autoConnect: false)));
      async.elapse(Duration.zero);
      expect(attempt().done, isTrue);
      async.elapse(const Duration(milliseconds: 100));
      expect(events.last.state, PlatformConnectionState.disconnected);
      expect(events.last.error!.nativeCode, 0x13);
      // Only the requested number of connections is rejected.
      track(fake.connect(p.id.value, PlatformConnectOptions(autoConnect: false)));
      async.elapse(const Duration(seconds: 1));
      expect(p.connected, isTrue);
    });
  });

  test('Appendix C: notify counter at a configurable rate', () {
    fakeAsync((async) {
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = track(connectAndDiscover(fake, p));
      async.elapse(Duration.zero);
      final list = services().value! as List<PlatformService>;
      final counter = charHandle(list, ObcConf.notifyCounter);
      final gatt = collect(fake.gattEvents);
      track(
        fake.writeCharacteristic(
          p.id.value,
          charHandle(list, ObcConf.controlPoint),
          Uint8List.fromList([ObcConf.cmdNotifyPeriod, 100, 0]),
          PlatformWriteType.withResponse,
        ),
      );
      track(fake.setNotifyMode(p.id.value, counter, PlatformNotifyMode.notify));
      async.elapse(const Duration(milliseconds: 350));
      expect(gatt.map((e) => e.value), [
        [1, 0, 0, 0],
        [2, 0, 0, 0],
        [3, 0, 0, 0],
      ]);
      track(fake.setNotifyMode(p.id.value, counter, PlatformNotifyMode.off));
      async.elapse(const Duration(seconds: 1));
      expect(gatt, hasLength(3));
    });
  });

  test('indicate characteristics send written values to subscribers', () async {
    final peer = await Peer.connect();
    await peer.fake.setNotifyMode(peer.id, peer.h(ObcConf.indicate), PlatformNotifyMode.indicate);
    final gatt = collect(peer.fake.gattEvents);
    await peer.write(ObcConf.indicate, [4, 2]);
    await settle();
    expect(gatt.single.value, [4, 2]);
  });
}
