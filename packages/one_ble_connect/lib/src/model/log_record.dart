import 'enums.dart';
import 'identifiers.dart';

/// One structured log record (api.md §9). Nothing leaves the device.
final class BleLogRecord {
  const BleLogRecord._({
    required this.time,
    required this.level,
    required this.category,
    required this.message,
    this.deviceId,
    this.error,
  });

  /// When it was logged (core clock).
  final DateTime time;

  /// Severity.
  final BleLogLevel level;

  /// Area: "scan", "gatt", "queue", "native.android", …
  final String category;

  /// Description.
  final String message;

  /// The device involved, if any.
  final DeviceId? deviceId;

  /// The error involved, if any.
  final Object? error;

  @override
  String toString() =>
      '${time.toIso8601String()} ${level.name} [$category]${deviceId == null ? '' : ' ${deviceId!.value}'} '
      '$message${error == null ? '' : ' ($error)'}';
}

/// Internal: creates a record.
BleLogRecord createLogRecord({
  required DateTime time,
  required BleLogLevel level,
  required String category,
  required String message,
  DeviceId? deviceId,
  Object? error,
}) => BleLogRecord._(
  time: time,
  level: level,
  category: category,
  message: message,
  deviceId: deviceId,
  error: error,
);
