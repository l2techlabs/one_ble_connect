import 'dart:async';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import 'support.dart';

final BleUuid a = BleUuid.short(0xa001);
final BleUuid b = BleUuid.short(0xa002);
final BleUuid desc = BleUuid.short(0x2901);
final BleUuid cccd = BleUuid.short(0x2902);

Uint8List bytes(List<int> v) => Uint8List.fromList(v);

void main() {
  tearDown(FakeBle.uninstall);

  group('discoverServices', () {
    test(
      'bridge shape: properties bitmask, CCCD added, included services, monotonic handles',
      () async {
        final fake = FakeBle.install();
        final inc = VirtualService(uuid: b, primary: false);
        final p = VirtualPeripheral(
          id: const DeviceId('p1'),
          services: [
            VirtualService(
              uuid: svc,
              included: [inc],
              characteristics: [
                VirtualCharacteristic(
                  uuid: a,
                  properties: const CharacteristicProperties(
                    read: true,
                    write: true,
                    writeWithoutResponse: true,
                    notify: true,
                    indicate: true,
                  ),
                  descriptors: [VirtualDescriptor(uuid: desc)],
                ),
              ],
            ),
          ],
        );
        final services = await connectAndDiscover(fake, p);
        expect(services.map((s) => (s.uuid, s.isPrimary)), [(svc.value, true), (b.value, false)]);
        final c = services.first.characteristics.single;
        expect(c.properties, 0x02 | 0x04 | 0x08 | 0x10 | 0x20);
        expect(c.descriptors.map((d) => d.uuid), [desc.value, cccd.value]);
        expect(services.first.includedServiceHandles, [services[1].handle]);
        final handles = [
          for (final s in services) ...[
            s.handle,
            for (final c in s.characteristics) ...[
              c.handle,
              for (final d in c.descriptors) d.handle,
            ],
          ],
        ];
        expect(handles.toSet(), hasLength(handles.length));
        // Same attributes keep their handles on rediscovery.
        final again = await fake.discoverServices('p1');
        expect(again.first.characteristics.single.handle, c.handle);
        // A new connection starts a new counter; an unknown handle fails notFound.
        await expectLater(fake.readCharacteristic('p1', 999), throwsPlatform('notFound'));
      },
    );

    test(
      'services changed: removed handles fail notFound; event where the profile has it',
      () async {
        for (final (profile, event) in [
          (FakeProfile.android34, true),
          (FakeProfile.android30, false),
        ]) {
          final fake = FakeBle.install(profile: profile);
          final p = peripheral();
          final services = await connectAndDiscover(fake, p);
          final h = charHandle(services, chr);
          final gatt = collect(fake.gattEvents);
          p.setServices([VirtualService(uuid: svc)]);
          await settle();
          expect(
            gatt.map((e) => e.kind),
            event ? [PlatformGattEventKind.servicesChanged] : isEmpty,
          );
          await expectLater(fake.readCharacteristic('p1', h), throwsPlatform('notFound'));
          FakeBle.uninstall();
        }
      },
    );
  });

  group('read / write (ATT behaviour)', () {
    late FakeBle fake;
    late VirtualPeripheral p;
    late List<PlatformService> services;
    final writes = <(List<int>, bool)>[];

    setUp(() async {
      writes.clear();
      fake = FakeBle.install();
      p = peripheral(
        characteristics: [
          VirtualCharacteristic(
            uuid: a,
            properties: const CharacteristicProperties(
              read: true,
              write: true,
              writeWithoutResponse: true,
            ),
            value: const [1],
            descriptors: [
              VirtualDescriptor(uuid: desc, value: const [7]),
              VirtualDescriptor(
                uuid: b,
                permissions: const GattPermissions(read: true, write: true),
              ),
            ],
          ),
          VirtualCharacteristic(
            uuid: b,
            properties: const CharacteristicProperties(read: true, write: true),
            onRead: () => throw const VirtualAttError(GattStatus.application(0x80)),
            onWrite: (v, r) => writes.add((v.toList(), r)),
          ),
          VirtualCharacteristic(
            uuid: svc,
            properties: const CharacteristicProperties(write: true),
            permissions: const GattPermissions(write: true),
          ),
          VirtualCharacteristic(
            uuid: chr,
            properties: const CharacteristicProperties(read: true, write: true),
            permissions: const GattPermissions(encryptedRead: true, encryptedWrite: true),
            value: const [9],
          ),
        ],
      );
      services = await connectAndDiscover(fake, p);
    });

    int h(BleUuid u) => charHandle(services, u);
    int d(BleUuid u) => services.first.characteristics.first.descriptors
        .firstWhere((x) => x.uuid == u.value)
        .handle;

    test('read returns the value; write stores it (default handlers)', () async {
      expect(await fake.readCharacteristic('p1', h(a)), [1]);
      await fake.writeCharacteristic('p1', h(a), bytes([4, 5]), PlatformWriteType.withResponse);
      expect(p.characteristic(svc, a).value, [4, 5]);
      expect(await fake.readCharacteristic('p1', h(a)), [4, 5]);
    });

    test(
      'onRead / onWrite and VirtualAttError → gattError with the ATT code, profile domain',
      () async {
        await expectLater(
          fake.readCharacteristic('p1', h(b)),
          throwsPlatform('gattError', nativeCode: 0x80, domain: 'gatt'),
        );
        await fake.writeCharacteristic('p1', h(b), bytes([1]), PlatformWriteType.withResponse);
        expect(writes.single.$1, [1]);
        expect(writes.single.$2, isTrue);
      },
    );

    test('no read property/permission → readNotPermitted; no write → writeNotPermitted', () async {
      await expectLater(
        fake.readCharacteristic('p1', h(svc)),
        throwsPlatform('gattError', nativeCode: 0x02),
      );
      await expectLater(
        fake.writeCharacteristic('p1', h(b), bytes([1]), PlatformWriteType.withoutResponse),
        completes, // no response, so no error either
      );
      expect(writes, isEmpty);
      await expectLater(
        fake.writeDescriptor('p1', d(desc), bytes([1])),
        throwsPlatform('gattError', nativeCode: 0x03),
      );
    });

    test('over 512 bytes → invalidAttributeLength', () async {
      await expectLater(
        fake.writeCharacteristic('p1', h(a), Uint8List(513), PlatformWriteType.withResponse),
        throwsPlatform('gattError', nativeCode: 0x0d),
      );
    });

    test('encrypted attributes need a bond: insufficientAuthentication', () async {
      await expectLater(
        fake.readCharacteristic('p1', h(chr)),
        throwsPlatform('gattError', nativeCode: 0x05),
      );
      await expectLater(
        fake.writeCharacteristic('p1', h(chr), bytes([1]), PlatformWriteType.withResponse),
        throwsPlatform('gattError', nativeCode: 0x05),
      );
      p.bonded = true;
      expect(await fake.readCharacteristic('p1', h(chr)), [9]);
    });

    test('iOS reports ATT errors in CBATTErrorDomain', () async {
      fake.profile = FakeProfile.ios18;
      await expectLater(
        fake.readCharacteristic('p1', h(b)),
        throwsPlatform('gattError', nativeCode: 0x80, domain: 'CBATTErrorDomain'),
      );
    });

    test('withoutResponse writes are applied', () async {
      await fake.writeCharacteristic('p1', h(a), bytes([3]), PlatformWriteType.withoutResponse);
      expect(p.characteristic(svc, a).value, [3]);
    });

    test('descriptors: read and write', () async {
      expect(await fake.readDescriptor('p1', d(desc)), [7]);
      await fake.writeDescriptor('p1', d(b), bytes([1, 2]));
      expect(await fake.readDescriptor('p1', d(b)), [1, 2]);
    });

    test('reliable write: buffered until execute, dropped on abort', () async {
      await fake.beginReliableWrite('p1');
      await fake.writeCharacteristic('p1', h(a), bytes([8]), PlatformWriteType.withResponse);
      expect(p.characteristic(svc, a).value, [1]);
      await fake.executeReliableWrite('p1');
      expect(p.characteristic(svc, a).value, [8]);
      await fake.beginReliableWrite('p1');
      await fake.writeCharacteristic('p1', h(a), bytes([9]), PlatformWriteType.withResponse);
      await fake.abortReliableWrite('p1');
      expect(p.characteristic(svc, a).value, [8]);
      fake.profile = FakeProfile.ios18;
      await expectLater(fake.beginReliableWrite('p1'), throwsPlatform('notSupported'));
    });
  });

  group('subscriptions', () {
    VirtualPeripheral notifier({
      FutureOr<void> Function(SubscribeMode?)? onCccdWrite,
      bool indicate = false,
    }) => peripheral(
      characteristics: [
        VirtualCharacteristic(
          uuid: chr,
          properties: CharacteristicProperties(read: true, notify: true, indicate: indicate),
          value: const [1],
          onCccdWrite: onCccdWrite,
        ),
      ],
    );

    test(
      'setNotifyMode writes the CCCD; notify reaches gattEvents only while subscribed',
      () async {
        final fake = FakeBle.install();
        final p = notifier();
        final h = charHandle(await connectAndDiscover(fake, p), chr);
        final c = p.characteristic(svc, chr);
        final gatt = collect(fake.gattEvents);
        c.notify([0]);
        await fake.setNotifyMode('p1', h, PlatformNotifyMode.notify);
        expect(c.subscription, SubscribeMode.notify);
        c.notify([5]);
        c.notify();
        await fake.setNotifyMode('p1', h, PlatformNotifyMode.off);
        c.notify([6]);
        await settle();
        expect(
          [for (final e in gatt) '${e.kind.name} ${e.characteristicHandle} ${e.value}'],
          ['notification $h [5]', 'notification $h [1]'],
        );
        expect(c.subscription, isNull);
      },
    );

    test('notify inside onCccdWrite reaches the core before the CCCD write completes', () async {
      final fake = FakeBle.install();
      late VirtualCharacteristic c;
      final p = notifier(onCccdWrite: (mode) => c.notify([42]));
      c = p.characteristic(svc, chr);
      final h = charHandle(await connectAndDiscover(fake, p), chr);
      final order = <String>[];
      fake.gattEvents.listen((e) => order.add('notification ${e.value}'));
      await fake.setNotifyMode('p1', h, PlatformNotifyMode.notify).then((_) => order.add('done'));
      expect(order, ['notification [42]', 'done']);
    });

    test('unsupported mode: Android rejects the CCCD value; iOS enables notify instead', () async {
      var fake = FakeBle.install();
      var p = notifier();
      var h = charHandle(await connectAndDiscover(fake, p), chr);
      await expectLater(
        fake.setNotifyMode('p1', h, PlatformNotifyMode.indicate),
        throwsPlatform('gattError', nativeCode: 0xfd),
      );
      fake = FakeBle.install(profile: FakeProfile.ios18);
      p = notifier(indicate: true);
      h = charHandle(await connectAndDiscover(fake, p), chr);
      await fake.setNotifyMode('p1', h, PlatformNotifyMode.indicate);
      expect(p.characteristic(svc, chr).subscription, SubscribeMode.notify);
    });

    test('Android CCCD write through writeDescriptor; iOS refuses it', () async {
      var fake = FakeBle.install();
      var p = notifier(indicate: true);
      var services = await connectAndDiscover(fake, p);
      int cccdHandle() => services.first.characteristics.single.descriptors.single.handle;
      await fake.writeDescriptor('p1', cccdHandle(), bytes([2, 0]));
      expect(p.characteristic(svc, chr).subscription, SubscribeMode.indicate);
      expect(await fake.readDescriptor('p1', cccdHandle()), [2, 0]);
      fake = FakeBle.install(profile: FakeProfile.ios18);
      p = notifier();
      services = await connectAndDiscover(fake, p);
      await expectLater(
        fake.writeDescriptor('p1', cccdHandle(), bytes([1, 0])),
        throwsPlatform('notSupported'),
      );
    });

    test('no notify/indicate → notFound (no CCCD)', () async {
      final fake = FakeBle.install();
      final services = await connectAndDiscover(
        fake,
        peripheral(
          characteristics: [
            VirtualCharacteristic(
              uuid: chr,
              properties: const CharacteristicProperties(read: true),
            ),
          ],
        ),
      );
      await expectLater(
        fake.setNotifyMode('p1', charHandle(services, chr), PlatformNotifyMode.notify),
        throwsPlatform('notFound'),
      );
    });

    test(
      'iOS: a read on a subscribed characteristic is also a notification (bridge contract)',
      () async {
        final fake = FakeBle.install(profile: FakeProfile.ios18);
        final p = notifier();
        final h = charHandle(await connectAndDiscover(fake, p), chr);
        await fake.setNotifyMode('p1', h, PlatformNotifyMode.notify);
        final gatt = collect(fake.gattEvents);
        expect(await fake.readCharacteristic('p1', h), [1]);
        await settle();
        expect(gatt.single.value, [1]);
      },
    );

    for (final race in [true, false]) {
      test('readCompletesWithNotification $race: notification during a pending read (B-GR-2)', () {
        fakeAsync((async) {
          final fake = FakeBle.install(
            profile: FakeProfile.ios18.copyWith(readCompletesWithNotification: race),
          );
          final gate = Completer<List<int>>();
          final p = peripheral(
            characteristics: [
              VirtualCharacteristic(
                uuid: chr,
                properties: const CharacteristicProperties(read: true, notify: true),
                onRead: () => gate.future,
              ),
            ],
          );
          final c = p.characteristic(svc, chr);
          final services = track(connectAndDiscover(fake, p));
          async.elapse(Duration.zero);
          final h = charHandle(services().value! as List<PlatformService>, chr);
          track(fake.setNotifyMode('p1', h, PlatformNotifyMode.notify));
          async.flushMicrotasks();
          final gatt = collect(fake.gattEvents);
          final read = track(fake.readCharacteristic('p1', h));
          async.flushMicrotasks(); // the read is pending at the peer
          c.notify([77]);
          async.flushMicrotasks();
          expect(read().done, race);
          gate.complete([1]);
          async.flushMicrotasks();
          expect(read().value, race ? [77] : [1]);
          // Either way subscribers see both values (iOS cannot tell them apart).
          expect(gatt.map((e) => e.value), [
            [77],
            [1],
          ]);
        });
      });
    }
  });

  group('link', () {
    test('MTU perRequest (Android < 34): min(desired, os, peer), mtuChanged on change', () async {
      final fake = FakeBle.install(profile: FakeProfile.android33);
      final p = peripheral()..maxMtu = 247;
      await connectAndDiscover(fake, p);
      final gatt = collect(fake.gattEvents);
      expect(await fake.getMtu('p1'), 23);
      expect(await fake.requestMtu('p1', 100), 100);
      expect(await fake.requestMtu('p1', 517), 247);
      expect(await fake.requestMtu('p1', 247), 247);
      expect(await fake.maxWriteLength('p1', PlatformWriteType.withoutResponse), 244);
      expect(await fake.maxWriteLength('p1', PlatformWriteType.withResponse), 512);
      await settle();
      expect(gatt.map((e) => (e.kind, e.mtu)), [
        (PlatformGattEventKind.mtuChanged, 100),
        (PlatformGattEventKind.mtuChanged, 247),
      ]);
    });

    test('MTU android34Once: 517 (capped by the peer) on the first request only', () async {
      final fake = FakeBle.install();
      await connectAndDiscover(fake, peripheral());
      expect(await fake.requestMtu('p1', 50), 517);
      expect(await fake.requestMtu('p1', 50), 517);
    });

    test('MTU iosAutomatic: set right after connect, requestMtu returns it', () async {
      final fake = FakeBle.install(profile: FakeProfile.ios18);
      final gatt = collect(fake.gattEvents);
      await connectAndDiscover(fake, peripheral());
      expect(await fake.getMtu('p1'), 185);
      expect(await fake.requestMtu('p1', 517), 185);
      expect(await fake.maxWriteLength('p1', PlatformWriteType.withoutResponse), 182);
      await settle();
      expect(gatt.single.mtu, 185);
    });

    test('readRssi, requestConnectionPriority, setPreferredPhy, readPhy', () async {
      final fake = FakeBle.install();
      final p = peripheral()..rssi = -42;
      await connectAndDiscover(fake, p);
      expect(await fake.readRssi('p1'), -42);
      await fake.requestConnectionPriority('p1', PlatformConnectionPriority.high);
      expect((await fake.readPhy('p1')).tx, PlatformPhy.le1M);
      final phy = await fake.setPreferredPhy(
        'p1',
        [PlatformPhy.le2M],
        [PlatformPhy.leCoded],
        PlatformCodedPhyOption.s8,
      );
      expect([phy.tx, phy.rx], [PlatformPhy.le2M, PlatformPhy.leCoded]);
      expect((await fake.readPhy('p1')).rx, PlatformPhy.leCoded);
      fake.profile = FakeProfile.ios18;
      await expectLater(fake.readPhy('p1'), throwsPlatform('notSupported'));
      await expectLater(
        fake.requestConnectionPriority('p1', PlatformConnectionPriority.high),
        throwsPlatform('notSupported'),
      );
    });
  });

  group('security', () {
    Future<(FakeBle, VirtualPeripheral, List<PlatformGattEvent>)> setup(
      FakeBondOutcome outcome, {
      FakeProfile? profile,
    }) async {
      final fake = FakeBle.install(profile: profile);
      final p = peripheral()..bondOutcome = outcome;
      fake.addPeripheral(p);
      return (fake, p, collect(fake.gattEvents));
    }

    List<PlatformBondState?> bondStates(List<PlatformGattEvent> e) => [
      for (final x in e) x.bondState,
    ];

    test('bonded: bonding → bonded', () async {
      final (fake, p, gatt) = await setup(FakeBondOutcome.bonded);
      expect(await fake.getBondState('p1'), PlatformBondState.none);
      expect(await fake.createBond('p1'), PlatformBondState.bonding);
      await settle();
      expect(bondStates(gatt), [PlatformBondState.bonding, PlatformBondState.bonded]);
      expect(p.bonded, isTrue);
      expect(await fake.getBondState('p1'), PlatformBondState.bonded);
      expect(await fake.createBond('p1'), PlatformBondState.bonded);
    });

    test('fallsBackToNone: bonding → none', () async {
      final (fake, p, gatt) = await setup(FakeBondOutcome.fallsBackToNone);
      await fake.createBond('p1');
      await settle();
      expect(bondStates(gatt), [PlatformBondState.bonding, PlatformBondState.none]);
      expect(p.bonded, isFalse);
    });

    test('noAnswer: bonding, then nothing', () async {
      final (fake, _, gatt) = await setup(FakeBondOutcome.noAnswer);
      await fake.createBond('p1');
      await settle();
      expect(bondStates(gatt), [PlatformBondState.bonding]);
      expect(await fake.getBondState('p1'), PlatformBondState.bonding);
    });

    test('removeBond: Android 36 only', () async {
      var (fake, p, gatt) = await setup(FakeBondOutcome.bonded, profile: FakeProfile.android36);
      p.bonded = true;
      await fake.removeBond('p1');
      await settle();
      expect(p.bonded, isFalse);
      expect(bondStates(gatt), [PlatformBondState.none]);
      (fake, p, gatt) = await setup(FakeBondOutcome.bonded, profile: FakeProfile.android34);
      await expectLater(fake.removeBond('p1'), throwsPlatform('notSupported'));
    });

    test('iOS: bond state unknown; createBond / removeBond → notSupported', () async {
      final (fake, _, _) = await setup(FakeBondOutcome.bonded, profile: FakeProfile.ios18);
      expect(await fake.getBondState('p1'), PlatformBondState.unknown);
      await expectLater(fake.createBond('p1'), throwsPlatform('notSupported'));
      await expectLater(fake.removeBond('p1'), throwsPlatform('notSupported'));
    });
  });
}
