import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

void main() {
  const hr = '0000180d-0000-1000-8000-00805f9b34fb';

  group('BleUuid.parse', () {
    test('16-bit short form', () => expect(BleUuid.parse('180D').value, hr));
    test('32-bit short form', () {
      expect(BleUuid.parse('1234ABCD').value, '1234abcd-0000-1000-8000-00805f9b34fb');
    });
    test('full form, any case, with or without dashes', () {
      expect(BleUuid.parse('0000180D-0000-1000-8000-00805F9B34FB').value, hr);
      expect(BleUuid.parse('0000180d00001000800000805f9b34fb').value, hr);
    });
    test('vendor UUID stays as is', () {
      expect(
        BleUuid.parse('6E400001-B5A3-F393-E0A9-E50E24DCCA9E').value,
        '6e400001-b5a3-f393-e0a9-e50e24dcca9e',
      );
    });
    for (final bad in [
      '',
      '18',
      'xyz1',
      '180d-',
      '0000180d-0000-1000-8000-00805f9b34f',
      'g000180d00001000800000805f9b34fb',
    ]) {
      test('rejects "$bad"', () => expect(() => BleUuid.parse(bad), throwsFormatException));
    }
  });

  group('BleUuid.short', () {
    test('16-bit', () => expect(BleUuid.short(0x180d).value, hr));
    test('32-bit', () => expect(BleUuid.short(0x1234abcd).shortValue, 0x1234abcd));
    test('rejects out of range', () {
      expect(() => BleUuid.short(-1), throwsArgumentError);
      expect(() => BleUuid.short(0x100000000), throwsArgumentError);
    });
  });

  group('shortValue', () {
    test('on the base UUID', () => expect(BleUuid.parse(hr).shortValue, 0x180d));
    test(
      'off the base UUID',
      () => expect(BleUuid.parse('6e400001-b5a3-f393-e0a9-e50e24dcca9e').shortValue, isNull),
    );
  });

  group('bytes (little-endian, as on air)', () {
    test('2 bytes', () => expect(BleUuid.fromBytes([0x0d, 0x18]).value, hr));
    test(
      '4 bytes',
      () => expect(BleUuid.fromBytes([0xcd, 0xab, 0x34, 0x12]).shortValue, 0x1234abcd),
    );
    test('16 bytes round trip', () {
      final u = BleUuid.parse('6e400001-b5a3-f393-e0a9-e50e24dcca9e');
      final bytes = u.toBytes();
      expect(bytes, hasLength(16));
      expect(bytes.first, 0x9e);
      expect(bytes.last, 0x6e);
      expect(BleUuid.fromBytes(bytes), u);
    });
    test('shortest form for base UUIDs, full form on request', () {
      expect(BleUuid.short(0x180d).toBytes(), [0x0d, 0x18]);
      expect(BleUuid.short(0x1234abcd).toBytes(), [0xcd, 0xab, 0x34, 0x12]);
      expect(BleUuid.short(0x180d).toBytes(shortest: false), hasLength(16));
      expect(
        BleUuid.fromBytes(BleUuid.short(0x180d).toBytes(shortest: false)),
        BleUuid.short(0x180d),
      );
    });
    test('rejects other lengths and non-byte values', () {
      expect(() => BleUuid.fromBytes([1, 2, 3]), throwsArgumentError);
      expect(() => BleUuid.fromBytes([0x100, 0]), throwsArgumentError);
    });
    test('toBytes is a copy', () {
      final u = BleUuid.short(0x180d);
      u.toBytes()[0] = 0;
      expect(u.toBytes(), [0x0d, 0x18]);
    });
  });

  test('equality, hashCode, ordering, toString', () {
    final a = BleUuid.parse('180d');
    final b = BleUuid.short(0x180d);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a.compareTo(BleUuid.short(0x180f)), lessThan(0));
    expect(a.toString(), hr);
    expect({a, b}, hasLength(1));
  });

  test('DeviceId is an opaque string wrapper with value equality', () {
    const a = DeviceId('AA:BB');
    expect(a, const DeviceId('AA:BB'));
    expect(a.value, 'AA:BB');
  });
}
