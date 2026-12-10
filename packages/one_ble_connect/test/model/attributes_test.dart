import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

void main() {
  test('CharacteristicProperties defaults to nothing; client-only flags are false', () {
    const p = CharacteristicProperties(read: true, notify: true);
    expect(
      [p.read, p.write, p.writeWithoutResponse, p.notify, p.indicate],
      [true, false, false, true, false],
    );
    expect([p.authenticatedSignedWrites, p.broadcast, p.extendedProperties], [false, false, false]);
    expect(p, const CharacteristicProperties(read: true, notify: true));
    expect(p, isNot(const CharacteristicProperties(read: true)));
  });

  test('GattPermissions defaults to denied and compares by value', () {
    const g = GattPermissions(read: true, encryptedWrite: true);
    expect([g.read, g.write, g.encryptedRead, g.encryptedWrite], [true, false, false, true]);
    expect(g, const GattPermissions(read: true, encryptedWrite: true));
    expect(g.hashCode, const GattPermissions(read: true, encryptedWrite: true).hashCode);
  });

  test('AdvertiseData keeps its fields', () {
    final d = AdvertiseData(
      localName: 'x',
      serviceUuids: [BleUuid.short(0x180d)],
      manufacturerData: const {
        0xffff: [1],
      },
      serviceData: {
        BleUuid.short(0xfff0): const [2],
      },
      includeTxPower: true,
    );
    expect(d.localName, 'x');
    expect(d.serviceUuids, [BleUuid.short(0x180d)]);
    expect(d.manufacturerData[0xffff], [1]);
    expect(d.serviceData[BleUuid.short(0xfff0)], [2]);
    expect(d.includeTxPower, isTrue);
    const empty = AdvertiseData();
    expect([empty.localName, empty.includeTxPower], [null, false]);
  });
}
