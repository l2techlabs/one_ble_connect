import 'dart:async';

import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'adapter.dart';
import 'core/error_mapping.dart';
import 'core/guards.dart';
import 'core/logger.dart';
import 'model/capabilities.dart';
import 'model/devices.dart';
import 'model/enums.dart';
import 'model/errors.dart';
import 'model/identifiers.dart';

// BleCentral's system-device calls (api.md §3): systemConnectedDevices, knownDevices and
// systemConnectionEvents. bondedDevices lands with security (T-212b).

const String _category = 'central';

/// `BleCentral.systemConnectedDevices`.
@internal
Future<List<BleDevice>> systemConnected(List<BleUuid> withServices) async {
  final services = [for (final u in withServices) u.value];
  final p = await corePlatform();
  final caps = await BleAdapter.instance.capabilities();
  requireSupported(caps.systemConnectedDevices, 'systemConnectedDevices');
  // CoreBluetooth's retrieveConnectedPeripherals needs service UUIDs (ios.md §3.6).
  if (services.isEmpty && platformOf(caps) == 'ios') {
    throw const BleInvalidArgument(
      message: 'systemConnectedDevices needs at least one service in withServices on iOS',
    );
  }
  await requireRadio();
  return _devices('systemConnectedDevices', () => p.systemConnectedDevices(services));
}

/// `BleCentral.knownDevices`.
@internal
Future<List<BleDevice>> known(List<DeviceId> ids) async {
  final values = [for (final id in ids) id.value];
  final p = await corePlatform();
  await requireRadio();
  return _devices('knownDevices', () => p.knownDevices(values));
}

Future<List<BleDevice>> _devices(
  String operation,
  Future<List<PlatformDevice>> Function() call,
) async {
  try {
    return List.unmodifiable((await call()).map(deviceFromPlatform));
  } catch (e) {
    throw toBleException(e, ErrorContext(operation: operation));
  }
}

_SystemEvents _events = _SystemEvents();

/// `BleCentral.systemConnectionEvents`.
@internal
Stream<SystemConnectionEvent> systemEvents(List<BleUuid> services, List<DeviceId> ids) {
  // Copied now: later changes to the lists must not reach the registration.
  final s = {for (final u in services) u.value};
  final i = {for (final id in ids) id.value};
  final core = _events;
  _Listener? listener;
  late final StreamController<SystemConnectionEvent> controller;
  controller = StreamController<SystemConnectionEvent>(
    onListen: () => listener = core.listen(controller, s, i),
    onCancel: () => listener == null ? null : core.end(listener!),
  );
  return controller.stream;
}

/// Back to no listeners, without a native call (the fake or the new isolate's `initialize` drops
/// the native registration).
@internal
void resetSystemEvents() {
  _events.dispose();
  _events = _SystemEvents();
}

final class _Listener {
  _Listener(this.controller, this.services, this.ids);
  final StreamController<SystemConnectionEvent> controller;
  final Set<String> services;
  final Set<String> ids;
  bool ended = false;
  void Function()? unregister;
  Future<void>? done;

  bool get unfiltered => services.isEmpty && ids.isEmpty;

  /// Events only carry the id, so a listener with services cannot be narrowed in Dart: it gets
  /// every event the shared registration reports. An ids-only listener gets its ids only.
  bool wants(String id) => services.isNotEmpty || unfiltered || ids.contains(id);
}

/// The native registration, shared by every listener: its filter is the union of theirs (no
/// filter when one listener has none). It is re-registered when the union changes and stopped
/// after the last listener left. Native calls run one at a time.
final class _SystemEvents {
  final List<_Listener> listeners = [];
  StreamSubscription<PlatformSystemConnectionEvent>? _sub;

  /// The filter native has (services, ids); null = not registered.
  String? _registered;

  /// The native call in flight (start or stop), chained. Null until the first one, so no future
  /// is created outside the zone of the listener that uses it (fake time).
  Future<void>? _calls;
  bool _disposed = false;

  _Listener listen(
    StreamController<SystemConnectionEvent> controller,
    Set<String> services,
    Set<String> ids,
  ) {
    final l = _Listener(controller, services, ids);
    unawaited(_start(l));
    return l;
  }

  Future<void> _start(_Listener l) async {
    // Registered first, so a power-off while it is still starting ends it too (B-AD-3).
    l.unregister = onPowerOff(
      () => unawaited(end(l, error: const BlePoweredOff(message: 'Bluetooth turned off'))),
    );
    try {
      final p = await corePlatform();
      final caps = await BleAdapter.instance.capabilities();
      requireSupported(caps.systemConnectionEvents, 'systemConnectionEvents');
      await requireRadio();
      if (l.ended || _disposed) return;
      _sub ??= p.systemConnectionEvents.listen(
        _onEvent,
        onError: (Object e) => _failAll(_error(e)),
        onDone: () => _failAll(
          const BleUnknownError(message: 'The native system connection event stream ended'),
        ),
      );
      listeners.add(l);
      await _sync(p);
    } catch (e) {
      if (l.ended) return;
      await end(l, error: _error(e), stopNative: false);
    }
  }

  void _onEvent(PlatformSystemConnectionEvent e) {
    final event = systemConnectionEventFromPlatform(e);
    for (final l in [...listeners]) {
      if (!l.ended && l.wants(e.deviceId)) l.controller.add(event);
    }
  }

  /// The native stream failed or ended: every listener ends with [error]; native is stopped once.
  void _failAll(BleException error) {
    final all = [...listeners];
    listeners.clear();
    for (final l in all) {
      unawaited(end(l, error: error, stopNative: false));
    }
    if (!_disposed) unawaited(_sync(null).catchError((_) {}));
  }

  /// Ends [l] once: an [error] is its last event before the close. Without [stopNative]
  /// (power-off, a failed start) native is not called for it; otherwise native is re-registered
  /// for the listeners left, or stopped. Completes when that native call completed.
  Future<void> end(_Listener l, {BleException? error, bool? stopNative}) {
    if (l.done case final d?) return d;
    l.ended = true;
    l.unregister?.call();
    final wasRegistered = listeners.remove(l);
    final powerOff = error is BlePoweredOff;
    if (listeners.isEmpty) {
      unawaited(_sub?.cancel());
      _sub = null;
      // Power-off: the OS dropped the registration.
      if (powerOff) _registered = null;
    }
    final sync = wasRegistered && (stopNative ?? !powerOff) && !_disposed
        ? _sync(null).catchError((_) {})
        : Future<void>.value();
    return l.done = sync.then((_) {
      if (error != null) {
        coreLogger.log(
          BleLogLevel.warning,
          _category,
          () => 'systemConnectionEvents failed',
          error: error,
        );
        l.controller.addError(error);
      }
      unawaited(l.controller.close());
    });
  }

  /// Brings the native registration in line with [listeners], after the calls before it. A failed
  /// start is thrown (to the listener that caused it); a failed stop is logged.
  Future<void> _sync(BlePlatform? platform) {
    Future<void> apply() async {
      if (_disposed) return;
      final p = platform ?? await corePlatform();
      if (listeners.isEmpty) {
        if (_registered == null) return;
        _registered = null;
        try {
          coreLogger.log(BleLogLevel.debug, _category, () => 'stopSystemConnectionEvents');
          await p.stopSystemConnectionEvents();
        } catch (e) {
          coreLogger.log(
            BleLogLevel.warning,
            _category,
            () => 'stopSystemConnectionEvents failed',
            error: toBleException(e, const ErrorContext(operation: 'stopSystemConnectionEvents')),
          );
        }
        return;
      }
      final all = listeners.any((l) => l.unfiltered);
      final services = all ? <String>[] : {for (final l in listeners) ...l.services}.toList();
      final ids = all ? <String>[] : {for (final l in listeners) ...l.ids}.toList();
      final key = '$services $ids';
      if (key == _registered) return;
      _registered = key;
      try {
        coreLogger.log(
          BleLogLevel.debug,
          _category,
          () => 'startSystemConnectionEvents $services $ids',
        );
        await p.startSystemConnectionEvents(services, ids);
      } catch (_) {
        _registered = null; // unknown: the next change registers again
        rethrow;
      }
    }

    final previous = _calls;
    final next = previous == null ? apply() : previous.then((_) => apply());
    _calls = next.catchError((_) {});
    return next;
  }

  void dispose() {
    _disposed = true;
    for (final l in listeners) {
      l.ended = true;
      l.unregister?.call();
    }
    listeners.clear();
    unawaited(_sub?.cancel());
  }
}

BleException _error(Object e) =>
    toBleException(e, const ErrorContext(operation: 'systemConnectionEvents'));
