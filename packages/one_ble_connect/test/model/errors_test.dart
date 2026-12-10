import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/model/errors.dart' show gattStatusFromCode;

void main() {
  test('every BleException subtype is constructible and is a BleException', () {
    const id = DeviceId('d');
    final all = <BleException>[
      const BleNotSupported(feature: 'reliableWrite'),
      const BlePermissionDenied(permissions: ['BLUETOOTH_SCAN'], permanent: true),
      const BlePoweredOff(),
      const BleMisconfigured(fix: 'add NSBluetoothAlwaysUsageDescription'),
      const BleTimeout(operation: BleTimeoutOperation.read, after: Duration(seconds: 10)),
      const BleConnectionFailed(id: id, nativeCode: 133),
      const BleDisconnected(id: id),
      const BleCancelled(),
      const BleGattError(status: GattStatus.insufficientAuthentication, isSecurity: true),
      const BleGattNotFound(what: 'characteristic 2a37'),
      const BleWriteIncomplete(bytesSent: 40, cause: BleCancelled()),
      const BleBusy(),
      const BleScanInProgress(),
      const BleScanThrottled(retryAfter: Duration(seconds: 3)),
      const BleResourceExhausted(),
      const BleAdvertiseDataTooLarge(maxBytes: 31),
      const BleInvalidArgument(message: 'too long'),
      const BleInvalidState(message: 'second respond()'),
      const BleUnknownError(nativeCode: 257, nativeDetails: 'GATT_FAILURE'),
    ];
    expect(all.map((e) => e.runtimeType).toSet(), hasLength(19));
    for (final e in all) {
      expect(e.message, isNotEmpty, reason: '${e.runtimeType} needs a message');
      expect(e.toString(), contains(e.runtimeType.toString()));
    }
    expect((all[5] as BleConnectionFailed).nativeCode, 133);
  });

  test('the sealed hierarchy supports exhaustive switches', () {
    String kind(BleException e) => switch (e) {
      BleNotSupported() => 'ns',
      BlePermissionDenied() => 'pd',
      BlePoweredOff() => 'off',
      BleMisconfigured() => 'mc',
      BleTimeout() => 'to',
      BleConnectionFailed() => 'cf',
      BleDisconnected() => 'dc',
      BleCancelled() => 'cx',
      BleGattError() => 'ge',
      BleGattNotFound() => 'nf',
      BleWriteIncomplete() => 'wi',
      BleBusy() => 'bz',
      BleScanInProgress() => 'sip',
      BleScanThrottled() => 'st',
      BleResourceExhausted() => 're',
      BleAdvertiseDataTooLarge() => 'adl',
      BleInvalidArgument() => 'ia',
      BleInvalidState() => 'is',
      BleUnknownError() => 'u',
    };
    expect(kind(const BleBusy()), 'bz');
  });

  group('GattStatus (growable value set, D-17)', () {
    test('named statuses carry the ATT error codes', () {
      expect(GattStatus.success.code, 0x00);
      expect(GattStatus.readNotPermitted.code, 0x02);
      expect(GattStatus.writeNotPermitted.code, 0x03);
      expect(GattStatus.insufficientAuthentication.code, 0x05);
      expect(GattStatus.requestNotSupported.code, 0x06);
      expect(GattStatus.invalidOffset.code, 0x07);
      expect(GattStatus.insufficientAuthorization.code, 0x08);
      expect(GattStatus.prepareQueueFull.code, 0x09);
      expect(GattStatus.attributeNotFound.code, 0x0a);
      expect(GattStatus.attributeNotLong.code, 0x0b);
      expect(GattStatus.invalidAttributeLength.code, 0x0d);
      expect(GattStatus.unlikelyError.code, 0x0e);
      expect(GattStatus.insufficientEncryption.code, 0x0f);
      expect(GattStatus.insufficientResources.code, 0x11);
    });
    test('application errors 0x80–0x9F; value equality', () {
      expect(const GattStatus.application(0x80), const GattStatus.application(0x80));
      expect(const GattStatus.application(0x9f).code, 0x9f);
      // The constructor is const (api.md §6), so the range is checked by an assert.
      expect(() => GattStatus.application(0x7f), throwsA(isA<AssertionError>()));
      expect(() => GattStatus.application(0xa0), throwsA(isA<AssertionError>()));
    });
    test('gattStatusFromCode (internal) returns the named status or an application error', () {
      expect(gattStatusFromCode(0x05), same(GattStatus.insufficientAuthentication));
      expect(gattStatusFromCode(0x85), const GattStatus.application(0x85));
      expect(gattStatusFromCode(0x42), isNull);
    });
  });

  test('BleTimeoutOperation has the spec values with names', () {
    expect(
      [
        BleTimeoutOperation.connect,
        BleTimeoutOperation.read,
        BleTimeoutOperation.write,
        BleTimeoutOperation.readDescriptor,
        BleTimeoutOperation.writeDescriptor,
        BleTimeoutOperation.subscribe,
        BleTimeoutOperation.discover,
        BleTimeoutOperation.mtu,
        BleTimeoutOperation.rssi,
        BleTimeoutOperation.phy,
        BleTimeoutOperation.bond,
        BleTimeoutOperation.l2cap,
        BleTimeoutOperation.serverResponse,
      ].map((o) => o.name),
      [
        'connect',
        'read',
        'write',
        'readDescriptor',
        'writeDescriptor',
        'subscribe',
        'discover',
        'mtu',
        'rssi',
        'phy',
        'bond',
        'l2cap',
        'serverResponse',
      ],
    );
  });
}
