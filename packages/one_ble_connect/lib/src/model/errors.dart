import 'identifiers.dart';

/// An ATT status (Bluetooth Core ATT error codes). A growable value set, not an enum (D-17).
final class GattStatus {
  const GattStatus._(this.code);

  /// An ATT application error, 0x80–0x9F.
  const GattStatus.application(this.code)
    : assert(code >= 0x80 && code <= 0x9f, 'application errors are 0x80–0x9F');

  /// The ATT error code.
  final int code;

  /// Success (0x00).
  static const GattStatus success = GattStatus._(0x00);

  /// Read not permitted (0x02).
  static const GattStatus readNotPermitted = GattStatus._(0x02);

  /// Write not permitted (0x03).
  static const GattStatus writeNotPermitted = GattStatus._(0x03);

  /// Insufficient authentication (0x05).
  static const GattStatus insufficientAuthentication = GattStatus._(0x05);

  /// Request not supported (0x06).
  static const GattStatus requestNotSupported = GattStatus._(0x06);

  /// Invalid offset (0x07).
  static const GattStatus invalidOffset = GattStatus._(0x07);

  /// Insufficient authorization (0x08).
  static const GattStatus insufficientAuthorization = GattStatus._(0x08);

  /// Prepare queue full (0x09).
  static const GattStatus prepareQueueFull = GattStatus._(0x09);

  /// Attribute not found (0x0A).
  static const GattStatus attributeNotFound = GattStatus._(0x0a);

  /// Attribute not long (0x0B).
  static const GattStatus attributeNotLong = GattStatus._(0x0b);

  /// Invalid attribute value length (0x0D).
  static const GattStatus invalidAttributeLength = GattStatus._(0x0d);

  /// Unlikely error (0x0E).
  static const GattStatus unlikelyError = GattStatus._(0x0e);

  /// Insufficient encryption (0x0F).
  static const GattStatus insufficientEncryption = GattStatus._(0x0f);

  /// Insufficient resources (0x11).
  static const GattStatus insufficientResources = GattStatus._(0x11);

  @override
  bool operator ==(Object other) => other is GattStatus && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => 'GattStatus(0x${code.toRadixString(16).padLeft(2, '0')})';
}

const List<GattStatus> _named = [
  GattStatus.success,
  GattStatus.readNotPermitted,
  GattStatus.writeNotPermitted,
  GattStatus.insufficientAuthentication,
  GattStatus.requestNotSupported,
  GattStatus.invalidOffset,
  GattStatus.insufficientAuthorization,
  GattStatus.prepareQueueFull,
  GattStatus.attributeNotFound,
  GattStatus.attributeNotLong,
  GattStatus.invalidAttributeLength,
  GattStatus.unlikelyError,
  GattStatus.insufficientEncryption,
  GattStatus.insufficientResources,
];

/// Internal: the named status for [code], an application status for 0x80–0x9F, else null.
GattStatus? gattStatusFromCode(int code) {
  for (final s in _named) {
    if (s.code == code) return s;
  }
  return code >= 0x80 && code <= 0x9f ? GattStatus.application(code) : null;
}

/// The operation a [BleTimeout] refers to. A growable value set (D-17).
final class BleTimeoutOperation {
  const BleTimeoutOperation._(this.name);

  /// Operation name.
  final String name;

  /// Connecting.
  static const BleTimeoutOperation connect = BleTimeoutOperation._('connect');

  /// Reading a characteristic.
  static const BleTimeoutOperation read = BleTimeoutOperation._('read');

  /// Writing a characteristic.
  static const BleTimeoutOperation write = BleTimeoutOperation._('write');

  /// Reading a descriptor.
  static const BleTimeoutOperation readDescriptor = BleTimeoutOperation._('readDescriptor');

  /// Writing a descriptor.
  static const BleTimeoutOperation writeDescriptor = BleTimeoutOperation._('writeDescriptor');

  /// Subscribing (CCCD write).
  static const BleTimeoutOperation subscribe = BleTimeoutOperation._('subscribe');

  /// Service discovery.
  static const BleTimeoutOperation discover = BleTimeoutOperation._('discover');

  /// MTU request.
  static const BleTimeoutOperation mtu = BleTimeoutOperation._('mtu');

  /// RSSI read.
  static const BleTimeoutOperation rssi = BleTimeoutOperation._('rssi');

  /// PHY request or read.
  static const BleTimeoutOperation phy = BleTimeoutOperation._('phy');

  /// Bonding.
  static const BleTimeoutOperation bond = BleTimeoutOperation._('bond');

  /// L2CAP channel open.
  static const BleTimeoutOperation l2cap = BleTimeoutOperation._('l2cap');

  /// A GATT server request the app did not answer in time.
  static const BleTimeoutOperation serverResponse = BleTimeoutOperation._('serverResponse');

  @override
  String toString() => name;
}

/// Base of every one_ble_connect failure (api.md §11). Subtypes are frozen at 1.0 (D-17).
sealed class BleException implements Exception {
  // Named parameters cannot be private, so `message` is stored through an initializer.
  // ignore: prefer_initializing_formals
  const BleException({String? message, this.nativeCode, this.nativeDetails}) : _message = message;

  final String? _message;

  /// Human-readable description.
  String get message => _message ?? _defaultMessage;

  String get _defaultMessage;

  /// Raw platform status, when there is one.
  final int? nativeCode;

  /// Platform name or description of the failure, for logs.
  final Object? nativeDetails;

  @override
  String toString() {
    final code = nativeCode == null
        ? ''
        : ' [native $nativeCode${nativeDetails == null ? '' : ' $nativeDetails'}]';
    return '$runtimeType: $message$code';
  }
}

/// The feature is not available on this platform, OS version or hardware.
final class BleNotSupported extends BleException {
  /// Creates the error for [feature].
  const BleNotSupported({
    required this.feature,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// The unsupported feature.
  final String feature;

  @override
  String get _defaultMessage => '$feature is not supported here';
}

/// A required permission is missing.
final class BlePermissionDenied extends BleException {
  /// Creates the error.
  const BlePermissionDenied({
    this.permissions = const [],
    this.permanent = false,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// Missing permissions by native name (or "LOCATION_SERVICES").
  final List<String> permissions;

  /// The user denied permanently; only the settings page can fix it.
  final bool permanent;

  @override
  String get _defaultMessage => 'Bluetooth permission denied: ${permissions.join(', ')}';
}

/// Bluetooth is off.
final class BlePoweredOff extends BleException {
  /// Creates the error.
  const BlePoweredOff({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Bluetooth is off';
}

/// The app is not set up correctly (manifest, Info.plist, target SDK).
final class BleMisconfigured extends BleException {
  /// Creates the error with the [fix] to apply.
  const BleMisconfigured({required this.fix, super.message, super.nativeCode, super.nativeDetails});

  /// What to change in the app.
  final String fix;

  @override
  String get _defaultMessage => 'Misconfigured: $fix';
}

/// An operation did not complete in time.
final class BleTimeout extends BleException {
  /// Creates the error.
  const BleTimeout({
    required this.operation,
    required this.after,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// The operation that timed out.
  final BleTimeoutOperation operation;

  /// The timeout that elapsed; zero when unknown (e.g. a timeout reported by the OS itself).
  final Duration after;

  @override
  String get _defaultMessage => '$operation timed out after $after';
}

/// The link could not be established.
final class BleConnectionFailed extends BleException {
  /// Creates the error for device [id].
  const BleConnectionFailed({
    required this.id,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// The device.
  final DeviceId id;

  @override
  String get _defaultMessage => 'Connection to ${id.value} failed';
}

/// The device disconnected while an operation was pending.
final class BleDisconnected extends BleException {
  /// Creates the error for device [id].
  const BleDisconnected({required this.id, super.message, super.nativeCode, super.nativeDetails});

  /// The device.
  final DeviceId id;

  @override
  String get _defaultMessage => '${id.value} disconnected';
}

/// The caller cancelled the operation (cancelConnect, BleCancellation).
final class BleCancelled extends BleException {
  /// Creates the error.
  const BleCancelled({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Cancelled';
}

/// The remote device answered a GATT request with an error status.
final class BleGattError extends BleException {
  /// Creates the error.
  const BleGattError({
    required this.status,
    required this.isSecurity,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// The ATT status.
  final GattStatus status;

  /// Insufficient authentication, authorization or encryption.
  final bool isSecurity;

  @override
  String get _defaultMessage => 'GATT error $status';
}

/// A service, characteristic or descriptor is not (or no longer) present.
final class BleGattNotFound extends BleException {
  /// Creates the error describing [what] was not found.
  const BleGattNotFound({required this.what, super.message, super.nativeCode, super.nativeDetails});

  /// The missing attribute.
  final String what;

  @override
  String get _defaultMessage => 'Not found: $what';
}

/// A long write stopped part-way.
final class BleWriteIncomplete extends BleException {
  /// Creates the error.
  const BleWriteIncomplete({
    required this.bytesSent,
    required this.cause,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// Bytes accepted before the failure.
  final int bytesSent;

  /// Why it stopped.
  final BleException cause;

  @override
  String get _defaultMessage => 'Write stopped after $bytesSent bytes: ${cause.message}';
}

/// The stack was busy; the core already retried.
final class BleBusy extends BleException {
  /// Creates the error.
  const BleBusy({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Bluetooth stack busy';
}

/// A scan is already running.
final class BleScanInProgress extends BleException {
  /// Creates the error.
  const BleScanInProgress({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'A scan is already running';
}

/// Scans were started too often (Android).
final class BleScanThrottled extends BleException {
  /// Creates the error.
  const BleScanThrottled({
    required this.retryAfter,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// When a new scan may start; zero when unknown (native throttling does not say).
  final Duration retryAfter;

  @override
  String get _defaultMessage => 'Scan throttled; retry after $retryAfter';
}

/// Out of scanners, advertisers or connections.
final class BleResourceExhausted extends BleException {
  /// Creates the error.
  const BleResourceExhausted({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Bluetooth resources exhausted';
}

/// Advertising data does not fit.
final class BleAdvertiseDataTooLarge extends BleException {
  /// Creates the error.
  const BleAdvertiseDataTooLarge({
    required this.maxBytes,
    super.message,
    super.nativeCode,
    super.nativeDetails,
  });

  /// Maximum payload bytes (0 when the platform does not say).
  final int maxBytes;

  @override
  String get _defaultMessage => 'Advertising data too large (max $maxBytes bytes)';
}

/// An argument is invalid.
final class BleInvalidArgument extends BleException {
  /// Creates the error.
  const BleInvalidArgument({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Invalid argument';
}

/// The API was used out of order (e.g. a second respond()).
final class BleInvalidState extends BleException {
  /// Creates the error.
  const BleInvalidState({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Invalid state';
}

/// Anything else.
final class BleUnknownError extends BleException {
  /// Creates the error.
  const BleUnknownError({super.message, super.nativeCode, super.nativeDetails});

  @override
  String get _defaultMessage => 'Unknown Bluetooth error';
}
