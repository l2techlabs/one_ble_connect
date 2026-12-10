import 'package:flutter/services.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import '../model/errors.dart';
import '../model/identifiers.dart';

/// Where an error happened, used to fill in the [BleException].
final class ErrorContext {
  /// Creates a context.
  const ErrorContext({required this.operation, this.deviceId, this.timeoutOperation, this.timeout});

  /// The platform operation (BlePlatform method name).
  final String operation;

  /// The device involved, if any.
  final DeviceId? deviceId;

  /// The timeout category for native timeouts. Every call site passes it; when it is missing a
  /// native timeout is reported as `BleTimeoutOperation.connect`.
  final BleTimeoutOperation? timeoutOperation;

  /// The bound that elapsed when native reports a timeout, becoming `BleTimeout.after`. Pass it
  /// only when native ran exactly this bound; a timeout native ran on its own bound (unknown to
  /// the core: a GATT call in the operation queue, the native connect) leaves it out, and `after`
  /// is zero.
  final Duration? timeout;
}

/// Bridge contract (ble_api.dart, PlatformErrorDetails.nativeDomain): Android native reports remote
/// ATT errors with domain "gatt" and its own stack statuses with domain "gattStack" (classifying
/// busy / resource cases into the matching PlatformErrorCode itself). A stack authentication or
/// encryption failure is reported as domain "gatt" with ATT code 0x05 (or 0x0F) and the stack
/// constant's name in nativeName, so it maps to a security error. As a safety net,
/// the documented BluetoothGatt stack constants that fall in the ATT application range are never
/// treated as application errors even under "gatt": GATT_INTERNAL_ERROR, GATT_ERROR,
/// GATT_CONNECTION_CONGESTED, GATT_CONNECTION_TIMEOUT.
const Set<int> _androidStackStatuses = {0x81, 0x85, 0x8f, 0x93};

/// ATT codes that mean the link is not secure enough: insufficient authentication (0x05),
/// authorization (0x08), encryption key size (0x0C), encryption (0x0F).
const Set<int> _securityCodes = {0x05, 0x08, 0x0c, 0x0f};

final Map<String, PlatformErrorCode> _codesByName = {
  for (final c in PlatformErrorCode.values) c.name: c,
};

/// Maps any error from the platform layer to a [BleException] (behavior.md B-ER-1).
BleException toBleException(Object error, ErrorContext context) {
  if (error is BleException) return error;
  // Errors carried inside events (PlatformScanEvent.error, PlatformConnectionEvent.error).
  if (error is PlatformErrorDetails) return _fromDetails(error, null, context);
  if (error is PlatformException && error.details is PlatformErrorDetails) {
    return _fromDetails(error.details as PlatformErrorDetails, error.message, context);
  }
  // A PlatformException whose code is one of ours but without details.
  final known = error is PlatformException ? _codesByName[error.code] : null;
  if (error is PlatformException && known != null) {
    return _fromDetails(PlatformErrorDetails(code: known), error.message, context);
  }
  if (error is PlatformException) {
    return BleUnknownError(
      message: '${error.code}: ${error.message ?? ''}'.trim(),
      nativeDetails: error.details,
    );
  }
  if (error is MissingPluginException) {
    return BleUnknownError(message: 'No native implementation: ${error.message ?? ''}'.trim());
  }
  return BleUnknownError(message: error.toString());
}

BleException _fromDetails(PlatformErrorDetails d, String? message, ErrorContext c) {
  final code = d.nativeCode;
  final details = d.nativeName;
  final id = c.deviceId ?? const DeviceId('');
  return switch (d.code) {
    PlatformErrorCode.notSupported => BleNotSupported(
      feature: c.operation,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.permissionDenied => BlePermissionDenied(
      permissions: d.permissions ?? const [],
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.poweredOff => BlePoweredOff(
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.misconfigured => BleMisconfigured(
      fix: message ?? 'see the setup guide',
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.timeout => BleTimeout(
      operation: c.timeoutOperation ?? BleTimeoutOperation.connect,
      after: c.timeout ?? Duration.zero,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.connectionFailed => BleConnectionFailed(
      id: id,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.disconnected => BleDisconnected(
      id: id,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.gattError => _gattError(d, message),
    PlatformErrorCode.notFound => BleGattNotFound(
      what: message ?? c.operation,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.busy => BleBusy(message: message, nativeCode: code, nativeDetails: details),
    PlatformErrorCode.scanThrottled => BleScanThrottled(
      retryAfter: Duration.zero,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.resourceExhausted => BleResourceExhausted(
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.advertiseDataTooLarge => BleAdvertiseDataTooLarge(
      maxBytes: 0,
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.invalidArgument => BleInvalidArgument(
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.cancelled => BleCancelled(
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
    PlatformErrorCode.unknown => BleUnknownError(
      message: message,
      nativeCode: code,
      nativeDetails: details,
    ),
  };
}

BleGattError _gattError(PlatformErrorDetails d, String? message) {
  final raw = d.nativeCode;
  GattStatus? status;
  var attDomain = false;
  if (raw != null) {
    attDomain = d.nativeDomain == 'gatt' || d.nativeDomain == 'CBATTErrorDomain';
    final androidStack = d.nativeDomain == 'gatt' && _androidStackStatuses.contains(raw);
    if (attDomain && !androidStack) status = gattStatusFromCode(raw);
  }
  status ??= GattStatus.unlikelyError;
  return BleGattError(
    status: status,
    isSecurity: attDomain && _securityCodes.contains(raw),
    message: message,
    nativeCode: raw,
    nativeDetails: d.nativeName,
  );
}
