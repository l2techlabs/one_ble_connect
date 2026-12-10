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
    // Little-endian on air: the canonical string reversed byte by byte.
    expect(bytes.sublist(2, 18), [
      0xf0, 0xde, 0xbc, 0x9a, 0x78, 0x56, 0x34, 0x12, //
      0x78, 0x56, 0x34, 0x12, 0x78, 0x56, 0x34, 0x12,
    ]);
    expect(bytes.sublist(18), [0x02, 0x08, 0x4e]);
  });

  test('32-bit service data (0x20) and 128-bit solicited UUIDs (0x15)', () {
    final u128 = BleUuid.parse('00112233-4455-6677-8899-aabbccddeeff');
    final bytes = encodeAdvertisingData(
      flags: null,
      serviceData: {
        BleUuid.short(0x12345678): const [0x01],
      },
      solicitedServiceUuids: [u128],
    );
    expect(bytes, [
      17, 0x15, // solicited 128-bit
      0xff,
      0xee,
      0xdd,
      0xcc,
      0xbb,
      0xaa,
      0x99,
      0x88,
      0x77,
      0x66,
      0x55,
      0x44,
      0x33,
      0x22,
      0x11,
      0x00,
      0x06, 0x20, 0x78, 0x56, 0x34, 0x12, 0x01, // 32-bit service data
    ]);
  });

  group('validation (api.md §10.1)', () {
    test('flags outside 0–255 → RangeError', () {
      expect(() => encodeAdvertisingData(flags: 256), throwsRangeError);
      expect(() => encodeAdvertisingData(flags: -1), throwsRangeError);
    });

    test('company id outside 0–0xFFFF → RangeError', () {
      expect(() => encodeAdvertisingData(manufacturerData: const {0x10000: []}), throwsRangeError);
      expect(() => encodeAdvertisingData(manufacturerData: const {-1: []}), throwsRangeError);
    });

    test('tx power outside −127..127 → RangeError', () {
      expect(() => encodeAdvertisingData(txPowerLevel: 128), throwsRangeError);
      expect(() => encodeAdvertisingData(txPowerLevel: -128), throwsRangeError);
      expect(encodeAdvertisingData(flags: null, txPowerLevel: -127), [0x02, 0x0a, 0x81]);
    });

    test('data bytes outside 0–255 → ArgumentError', () {
      expect(
        () => encodeAdvertisingData(
          manufacturerData: const {
            1: [256],
          },
        ),
        throwsA(isA<ArgumentError>().having((e) => e is RangeError, 'is RangeError', isFalse)),
      );
      expect(
        () => encodeAdvertisingData(
          serviceData: {
            BleUuid.short(0x180d): const [-1],
          },
        ),
        throwsA(isA<ArgumentError>().having((e) => e is RangeError, 'is RangeError', isFalse)),
      );
    });

    test('an AD structure over 254 data bytes → ArgumentError', () {
      expect(
        () => encodeAdvertisingData(manufacturerData: {1: List.filled(253, 0)}),
        throwsArgumentError,
      );
      expect(encodeAdvertisingData(manufacturerData: {1: List.filled(252, 0)}), hasLength(3 + 256));
    });
  });
}
