import 'dart:async';

import '../model/enums.dart';
import '../model/identifiers.dart';
import '../model/log_record.dart';
import 'clock.dart';

/// The core's one logger, behind `BleAdapter.logs` / `logLevel`. `resetCore` restores its level.
final BleLogger coreLogger = BleLogger();

/// The core's log pipeline (api.md §9, behavior.md B-LG-1). In-process only: records go to the
/// [records] stream and nowhere else. Delivery is asynchronous (in order, timestamped at log time),
/// so a listener may log or call BLE APIs from its handler without re-entering the core.
final class BleLogger {
  final StreamController<BleLogRecord> _controller = StreamController<BleLogRecord>.broadcast();

  /// Minimum level that is emitted. Default warning; `off` emits nothing.
  BleLogLevel level = BleLogLevel.warning;

  /// Emitted records.
  Stream<BleLogRecord> get records => _controller.stream;

  /// Whether a record at [l] would be emitted.
  bool isEnabled(BleLogLevel l) =>
      l != BleLogLevel.off && level != BleLogLevel.off && l.index >= level.index;

  /// Logs a record. [message] is only built when the level is enabled.
  void log(
    BleLogLevel l,
    String category,
    String Function() message, {
    DeviceId? deviceId,
    Object? error,
  }) {
    if (!isEnabled(l) || !_controller.hasListener) return;
    _controller.add(
      createLogRecord(
        time: CoreClock.now(),
        level: l,
        category: category,
        message: message(),
        deviceId: deviceId,
        error: error,
      ),
    );
  }
}
