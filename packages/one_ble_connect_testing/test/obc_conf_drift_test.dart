import 'dart:io';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';
import 'package:one_ble_connect_testing/src/obc_conf.dart';

import 'support.dart';

/// Rows of the table under [heading] in docs/spec/obc-conf.md, cells trimmed.
List<List<String>> table(String heading) {
  final doc = File('../../docs/spec/obc-conf.md').readAsStringSync();
  final start = doc.indexOf('## $heading');
  expect(start, isNonNegative, reason: heading);
  final next = doc.indexOf('\n## ', start + 1);
  final section = doc.substring(start, next < 0 ? doc.length : next);
  return [
    for (final line in section.split('\n'))
      if (line.startsWith('| `'))
        line.split('|').map((c) => c.trim()).where((c) => c.isNotEmpty).toList(),
  ];
}

/// The backticked values of [cell].
List<String> ticks(String cell) => [for (final m in RegExp('`([^`]*)`').allMatches(cell)) m[1]!];

List<int> hex(String s) => [
  for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16),
];

final Map<String, BleUuid> uuids = {
  'service': ObcConf.service,
  'includedService': ObcConf.includedService,
  'extraService': ObcConf.extraService,
  'staticRead': ObcConf.staticRead,
  'echo': ObcConf.echo,
  'longValue': ObcConf.longValue,
  'sink': ObcConf.sink,
  'sinkCounter': ObcConf.sinkCounter,
  'notifyCounter': ObcConf.notifyCounter,
  'indicate': ObcConf.indicate,
  'notifyIndicate': ObcConf.notifyIndicate,
  'encrypted': ObcConf.encrypted,
  'sameUuid': ObcConf.sameUuid,
  'controlPoint': ObcConf.controlPoint,
  'writableDescriptor': ObcConf.writableDescriptor,
  'includedValue': ObcConf.includedValue,
  'extraValue': ObcConf.extraValue,
};

final Map<String, int> commands = {
  'cmdDisconnect': ObcConf.cmdDisconnect,
  'cmdRejectNext': ObcConf.cmdRejectNext,
  'cmdDelayNext': ObcConf.cmdDelayNext,
  'cmdAddService': ObcConf.cmdAddService,
  'cmdRemoveService': ObcConf.cmdRemoveService,
  'cmdRestartAdvertising': ObcConf.cmdRestartAdvertising,
  'cmdNotifyDuringRead': ObcConf.cmdNotifyDuringRead,
  'cmdRejectConnections': ObcConf.cmdRejectConnections,
  'cmdNotifyPeriod': ObcConf.cmdNotifyPeriod,
};

Set<String> propertyNames(CharacteristicProperties p) => {
  if (p.read) 'read',
  if (p.write) 'write',
  if (p.writeWithoutResponse) 'writeWithoutResponse',
  if (p.notify) 'notify',
  if (p.indicate) 'indicate',
};

Set<String> permissionNames(GattPermissions p) => {
  if (p.read) 'read',
  if (p.write) 'write',
  if (p.encryptedRead) 'encryptedRead',
  if (p.encryptedWrite) 'encryptedWrite',
};

Set<String> listed(String cell) =>
    ticks(cell).expand((t) => t.split(',')).map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();

void main() {
  tearDown(FakeBle.uninstall);

  test('every UUID in obc-conf.md matches ObcConf, and nothing is missing', () {
    final rows = table('UUIDs');
    expect({for (final r in rows) ticks(r[0]).single}, uuids.keys.toSet());
    for (final r in rows) {
      expect(uuids[ticks(r[0]).single], BleUuid.parse(ticks(r[1]).single), reason: r[0]);
    }
  });

  test('properties, permissions and fixed initial values match the virtual peer', () async {
    final fake = FakeBle.install();
    final p = VirtualPeripheral.conformancePeer();
    final services = await connectAndDiscover(fake, p);
    await fake.writeCharacteristic(
      p.id.value,
      charHandle(services, ObcConf.controlPoint),
      Uint8List.fromList([ObcConf.cmdAddService]),
      PlatformWriteType.withResponse,
    );
    await settle();
    final chars = <BleUuid, List<VirtualCharacteristic>>{};
    final descs = <BleUuid, VirtualDescriptor>{};
    for (final s in p.services) {
      for (final c in s.characteristics) {
        chars.putIfAbsent(c.uuid, () => []).add(c);
        for (final d in c.descriptors) {
          descs[d.uuid] = d;
        }
      }
    }
    for (final r in table('UUIDs')) {
      final uuid = uuids[ticks(r[0]).single]!;
      final cs = chars[uuid];
      if (cs != null) {
        for (final c in cs) {
          expect(propertyNames(c.properties), listed(r[3]), reason: '${r[0]} properties');
          expect(permissionNames(c.permissions), listed(r[4]), reason: '${r[0]} permissions');
        }
        final initial = ticks(r[5]);
        if (initial.length == 1 && RegExp(r'^[0-9a-f]+$').hasMatch(initial.single)) {
          expect(cs.first.value, hex(initial.single), reason: '${r[0]} initial value');
        }
      } else if (descs[uuid] case final d?) {
        expect(permissionNames(d.permissions), listed(r[4]), reason: r[0]);
        expect(d.value, hex(ticks(r[5]).single), reason: r[0]);
      } else {
        expect(p.services.map((s) => s.uuid), contains(uuid), reason: r[0]);
      }
    }
    expect(chars[ObcConf.sameUuid], hasLength(2));
  });

  test('control-point command bytes and lengths match ObcConf and the peer', () async {
    final rows = [
      for (final r in table('Control point'))
        if (ticks(r[0]).single.startsWith('cmd')) r,
    ];
    expect({for (final r in rows) ticks(r[0]).single}, commands.keys.toSet());
    final fake = FakeBle.install();
    final p = VirtualPeripheral.conformancePeer();
    final cp = charHandle(await connectAndDiscover(fake, p), ObcConf.controlPoint);
    for (final r in rows) {
      final byte = int.parse(ticks(r[1]).single.substring(2), radix: 16);
      final length = int.parse(ticks(r[3]).single);
      expect(commands[ticks(r[0]).single], byte, reason: r[0]);
      // One byte too many is rejected with invalid attribute value length.
      await expectLater(
        fake.writeCharacteristic(
          p.id.value,
          cp,
          Uint8List(length + 1)..[0] = byte,
          PlatformWriteType.withResponse,
        ),
        throwsPlatform('gattError', nativeCode: 0x0d),
        reason: r[0],
      );
    }
  });

  test('advertisement fields match ObcConf.advertisement()', () {
    final fields = {for (final r in table('Advertisement')) ticks(r[0]).single: ticks(r[1])};
    final adv = ObcConf.advertisement();
    expect(fields['name'], [ObcConf.name]);
    expect(fields['address'], [ObcConf.address]);
    expect(adv.address, ObcConf.address);
    expect(fields['advertisingData.serviceUuids'], ['service']);
    expect(adv.advertisingData.serviceUuids, [ObcConf.service]);
    final mfr = fields['advertisingData.manufacturerData']!;
    expect(adv.advertisingData.manufacturerData, {
      int.parse(mfr[0].substring(2), radix: 16): hex(mfr[1]),
    });
    expect(
      adv.advertisingData.includeTxPower,
      fields['advertisingData.includeTxPower']!.single == 'true',
    );
    expect(adv.scanResponse!.localName, fields['scanResponse.localName']!.single);
    final sd = fields['scanResponse.serviceData']!;
    expect(adv.scanResponse!.serviceData, {
      BleUuid.short(int.parse(sd[0].substring(2), radix: 16)): hex(sd[1]),
    });
    expect(adv.solicitedServiceUuids, [
      BleUuid.short(int.parse(fields['solicitedServiceUuids']!.single.substring(2), radix: 16)),
    ]);
    expect(adv.connectable, fields['connectable']!.single == 'true');
  });

  test('txPowerLevel and the address row', () {
    final fields = {for (final r in table('Advertisement')) ticks(r[0]).single: r[1]};
    expect(ObcConf.advertisement().txPowerLevel, int.parse(ticks(fields['txPowerLevel']!).single));
    expect(fields['address'], contains('public address'));
  });

  test('variant 2: connectable, non-scannable extended, both parts in one payload', () {
    final v0 = ObcConf.advertisement();
    final v2 = ObcConf.advertisement(variant: 2);
    expect([v2.extended, v2.connectable, v2.scanResponse], [true, true, null]);
    expect(v2.secondaryPhy, AdvertisementPhy.le1M);
    final d = v2.advertisingData;
    expect(d.serviceUuids, v0.advertisingData.serviceUuids);
    expect(d.manufacturerData, v0.advertisingData.manufacturerData);
    expect(d.includeTxPower, isTrue);
    expect(d.localName, v0.scanResponse!.localName);
    expect(d.serviceData, v0.scanResponse!.serviceData);
    expect(v2.solicitedServiceUuids, v0.solicitedServiceUuids);
    final payload = encodeAdvertisingData(
      serviceUuids: d.serviceUuids,
      solicitedServiceUuids: v2.solicitedServiceUuids,
      serviceData: d.serviceData,
      manufacturerData: d.manufacturerData,
      txPowerLevel: v2.txPowerLevel,
      localName: d.localName,
    );
    expect(payload.length, lessThanOrEqualTo(251));
    final variants = {for (final r in table('Advertisement')) ticks(r[0]).single: r[1]};
    expect(variants['2'], contains('non-scannable'));
  });

  test('default notify period 0: a subscribed notifyCounter sends nothing on its own', () {
    fakeAsync((async) {
      final row = table('Control point').firstWhere((r) => ticks(r[0]).single == 'notifyPeriod');
      expect(ticks(row[1]).first, '0');
      final fake = FakeBle.install();
      final p = VirtualPeripheral.conformancePeer();
      final services = track(connectAndDiscover(fake, p));
      async.elapse(Duration.zero);
      final h = charHandle(services().value! as List<PlatformService>, ObcConf.notifyCounter);
      final gatt = collect(fake.gattEvents);
      track(fake.setNotifyMode(p.id.value, h, PlatformNotifyMode.notify));
      async.elapse(const Duration(minutes: 1));
      expect(gatt, isEmpty);
    });
  });
}
