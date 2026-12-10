import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

void main() {
  test('default: flags only', () {
    expect(encodeAdvertisingData(), [0x02, 0x01, 0x06]);
    expect(encodeAdvertisingData(flags: null), isEmpty);
  });

  test('fixed order: flags, services, solicited, service data, manufacturer, tx power, name', () {
    final bytes = encodeAdvertisingData(
      localName: 'AB',
      txPowerLevel: -4,
      manufacturerData: const {
        0x0102: [9],
        0x0001: [8],
      },
      serviceData: {
        BleUuid.short(0xfff0): const [0xaa],
      },
      solicitedServiceUuids: [BleUuid.short(0xfff1)],
      serviceUuids: [BleUuid.short(0x180d), BleUuid.short(0x12345678)],
    );
    expect(bytes, [
      0x02, 0x01, 0x06, // flags
      0x03, 0x03, 0x0d, 0x18, // complete 16-bit list
      0x05, 0x05, 0x78, 0x56, 0x34, 0x12, // complete 32-bit list
      0x03, 0x14, 0xf1, 0xff, // solicited 16-bit
      0x04, 0x16, 0xf0, 0xff, 0xaa, // service data 16-bit
      0x04, 0xff, 0x01, 0x00, 0x08, // manufacturer 0x0001 first (ascending)
      0x04, 0xff, 0x02, 0x01, 0x09,
      0x02, 0x0a, 0xfc, // tx power -4
      0x03, 0x09, 0x41, 0x42, // complete local name
    ]);
  });

  test('128-bit UUIDs, shortened name', () {
    final uuid = BleUuid.parse('12345678-1234-5678-1234-56789abcdef0');
    final bytes = encodeAdvertisingData(
      flags: null,
      serviceUuids: [uuid],
      localName: 'N',
      shortenedName: true,
    );
    expect(bytes.sublist(0, 2), [17, 0x07]);
    expect(bytes.sublist(2, 18), uuid.toBytes());
    expect(bytes.sublist(18), [0x02, 0x08, 0x4e]);
  });
}
