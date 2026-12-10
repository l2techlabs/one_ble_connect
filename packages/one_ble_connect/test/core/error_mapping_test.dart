import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/error_mapping.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

PlatformException native(
  PlatformErrorCode code, {
  int? nativeCode,
  String? nativeName,
  String? domain,
  List<String>? permissions,
  String message = 'native message',
}) => PlatformException(
  code: code.name,
  message: message,
  details: PlatformErrorDetails(
    code: code,
    nativeCode: nativeCode,
    nativeName: nativeName,
    nativeDomain: domain,
    permissions: permissions,
  ),
);

void main() {
  const id = DeviceId('dev');
  const ctx = ErrorContext(
    operation: 'read',
    deviceId: id,
    timeoutOperation: BleTimeoutOperation.read,
  );

  test('every PlatformErrorCode maps to a BleException subtype (B-ER-1)', () {
    for (final code in PlatformErrorCode.values) {
      expect(toBleException(native(code), ctx), isA<BleException>(), reason: code.name);
    }
  });

  test('the mapping per code', () {
    expect(
      toBleException(native(PlatformErrorCode.notSupported), ctx),
      isA<BleNotSupported>().having((e) => e.feature, 'feature', 'read'),
    );
    expect(
      toBleException(
        native(PlatformErrorCode.permissionDenied, permissions: ['BLUETOOTH_CONNECT']),
        ctx,
      ),
      isA<BlePermissionDenied>().having((e) => e.permissions, 'permissions', ['BLUETOOTH_CONNECT']),
    );
    expect(toBleException(native(PlatformErrorCode.poweredOff), ctx), isA<BlePoweredOff>());
    expect(
      toBleException(native(PlatformErrorCode.misconfigured, message: 'add key'), ctx),
      isA<BleMisconfigured>().having((e) => e.fix, 'fix', 'add key'),
    );
    expect(
      toBleException(native(PlatformErrorCode.timeout), ctx),
      isA<BleTimeout>().having((e) => e.operation, 'operation', BleTimeoutOperation.read),
    );
    expect(
      toBleException(native(PlatformErrorCode.connectionFailed, nativeCode: 133), ctx),
      isA<BleConnectionFailed>()
          .having((e) => e.id, 'id', id)
          .having((e) => e.nativeCode, 'nativeCode', 133),
    );
    expect(toBleException(native(PlatformErrorCode.disconnected), ctx), isA<BleDisconnected>());
    expect(toBleException(native(PlatformErrorCode.notFound), ctx), isA<BleGattNotFound>());
    expect(toBleException(native(PlatformErrorCode.busy), ctx), isA<BleBusy>());
    expect(toBleException(native(PlatformErrorCode.scanThrottled), ctx), isA<BleScanThrottled>());
    expect(
      toBleException(native(PlatformErrorCode.resourceExhausted), ctx),
      isA<BleResourceExhausted>(),
    );
    expect(
      toBleException(native(PlatformErrorCode.advertiseDataTooLarge), ctx),
      isA<BleAdvertiseDataTooLarge>(),
    );
    expect(
      toBleException(native(PlatformErrorCode.invalidArgument), ctx),
      isA<BleInvalidArgument>(),
    );
    expect(toBleException(native(PlatformErrorCode.cancelled), ctx), isA<BleCancelled>());
    expect(
      toBleException(native(PlatformErrorCode.unknown, nativeCode: 9), ctx),
      isA<BleUnknownError>().having((e) => e.nativeCode, 'nativeCode', 9),
    );
  });

  group('GATT errors', () {
    test('ATT code from Android gatt domain', () {
      final e =
          toBleException(
                native(
                  PlatformErrorCode.gattError,
                  nativeCode: 5,
                  nativeName: 'GATT_INSUFFICIENT_AUTHENTICATION',
                  domain: 'gatt',
                ),
                ctx,
              )
              as BleGattError;
      expect(e.status, GattStatus.insufficientAuthentication);
      expect(e.isSecurity, isTrue);
      expect(e.nativeCode, 5);
      expect(e.nativeDetails, 'GATT_INSUFFICIENT_AUTHENTICATION');
    });
    test('ATT code from iOS CBATTErrorDomain', () {
      final e =
          toBleException(
                native(PlatformErrorCode.gattError, nativeCode: 0x0f, domain: 'CBATTErrorDomain'),
                ctx,
              )
              as BleGattError;
      expect(e.status, GattStatus.insufficientEncryption);
      expect(e.isSecurity, isTrue);
    });
    test('application error passes through', () {
      final e =
          toBleException(
                native(PlatformErrorCode.gattError, nativeCode: 0x80, domain: 'CBATTErrorDomain'),
                ctx,
              )
              as BleGattError;
      expect(e.status, const GattStatus.application(0x80));
      expect(e.isSecurity, isFalse);
    });
    test('Android stack statuses in the 0x80 range are not application errors', () {
      for (final code in [0x81, 0x85, 0x8f, 0x93]) {
        final e =
            toBleException(
                  native(PlatformErrorCode.gattError, nativeCode: code, domain: 'gatt'),
                  ctx,
                )
                as BleGattError;
        expect(e.status, GattStatus.unlikelyError, reason: '0x${code.toRadixString(16)}');
        expect(e.nativeCode, code);
      }
    });
    test('unknown or foreign-domain codes become unlikelyError, raw code kept', () {
      final e =
          toBleException(native(PlatformErrorCode.gattError, nativeCode: 257, domain: 'gatt'), ctx)
              as BleGattError;
      expect(e.status, GattStatus.unlikelyError);
      expect(e.nativeCode, 257);
      final ios =
          toBleException(
                native(PlatformErrorCode.gattError, nativeCode: 5, domain: 'CBErrorDomain'),
                ctx,
              )
              as BleGattError;
      expect(ios.status, GattStatus.unlikelyError);
    });
    test('authorization is a security error too', () {
      final e =
          toBleException(native(PlatformErrorCode.gattError, nativeCode: 8, domain: 'gatt'), ctx)
              as BleGattError;
      expect(e.isSecurity, isTrue);
    });
  });

  test('errors carried inside events (bare PlatformErrorDetails) are mapped too', () {
    final e = toBleException(
      PlatformErrorDetails(
        code: PlatformErrorCode.disconnected,
        nativeCode: 8,
        nativeDomain: 'gatt',
      ),
      ctx,
    );
    expect(e, isA<BleDisconnected>().having((e) => e.nativeCode, 'nativeCode', 8));
    expect(
      toBleException(
        PlatformErrorDetails(
          code: PlatformErrorCode.scanThrottled,
          nativeCode: 6,
          nativeDomain: 'scan',
        ),
        ctx,
      ),
      isA<BleScanThrottled>(),
    );
  });

  test('a PlatformException with one of our codes but no details is mapped by its code', () {
    expect(toBleException(PlatformException(code: 'busy', message: 'later'), ctx), isA<BleBusy>());
    expect(toBleException(PlatformException(code: 'poweredOff'), ctx), isA<BlePoweredOff>());
  });

  test('ATT 0x0C (insufficient encryption key size) is a security error', () {
    final e =
        toBleException(
              native(PlatformErrorCode.gattError, nativeCode: 0x0c, domain: 'CBATTErrorDomain'),
              ctx,
            )
            as BleGattError;
    expect(e.isSecurity, isTrue);
    expect(e.nativeCode, 0x0c);
  });

  test('Android stack statuses reported under "gattStack" are never application errors', () {
    final e =
        toBleException(
              native(PlatformErrorCode.gattError, nativeCode: 0x89, domain: 'gattStack'),
              ctx,
            )
            as BleGattError;
    expect(e.status, GattStatus.unlikelyError);
    expect(e.nativeCode, 0x89);
  });

  test('a PlatformException without our details becomes BleUnknownError', () {
    final e = toBleException(
      PlatformException(code: 'channel-error', message: 'Unable to establish connection'),
      ctx,
    );
    expect(e, isA<BleUnknownError>());
    expect(e.message, contains('Unable to establish connection'));
  });

  test('MissingPluginException and arbitrary objects become BleUnknownError', () {
    expect(toBleException(MissingPluginException('no impl'), ctx), isA<BleUnknownError>());
    expect(toBleException(StateError('boom'), ctx), isA<BleUnknownError>());
    expect(toBleException('a string', ctx), isA<BleUnknownError>());
  });

  test('a BleException passes through unchanged', () {
    const original = BleBusy();
    expect(toBleException(original, ctx), same(original));
  });

  test('a native timeout without a timeout operation in context still maps to BleTimeout', () {
    const bare = ErrorContext(operation: 'startScan');
    expect(toBleException(native(PlatformErrorCode.timeout), bare), isA<BleTimeout>());
  });
}
