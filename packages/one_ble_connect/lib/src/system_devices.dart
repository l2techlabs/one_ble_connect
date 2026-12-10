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

/// `BleCentral.systemConnectionEvents`: a broadcast stream per call (api.md §0 rule 3). Its first
/// listen joins the registration, its last cancel leaves it.
@internal
Stream<SystemConnectionEvent> systemEvents(List<BleUuid> services, List<DeviceId> ids) {
  // Copied now: later changes to the lists must not reach the registration.
  final s = {for (final u in services) u.value};
  final i = {for (final id in ids) id.value};
  late final _Call call;
  // Not closed on cancel, so the stream can be listened to again; the core closes it on an error
  // and on resetCore.
  // ignore: close_sinks
  final controller = StreamController<SystemConnectionEvent>.broadcast(
    onListen: () => _events.listen(call),
    onCancel: () => call.core?.end(call),
  );
  call = _Call(controller, s, i);
  return controller.stream;
}

/// Back to no registration, without a native call (the fake or the new isolate's `initialize`
/// drops the native registration). Open streams close.
@internal
void resetSystemEvents() {
  _events.dispose();
  _events = _SystemEvents();
}

/// One `systemConnectionEvents` call while it has listeners.
final class _Call {
  _Call(this.controller, this.services, this.ids);
  final StreamController<SystemConnectionEvent> controller;
  final Set<String> services;
  final Set<String> ids;

  /// The core it listens on; null when not listened to.
  _SystemEvents? core;
  bool ended = false;

  /// Counts the listens, so a listen that was cancelled while starting does not go on.
  int listens = 0;
  void Function()? unregister;

  bool sameFilter(_Call o) =>
      services.length == o.services.length &&
      services.containsAll(o.services) &&
      ids.length == o.ids.length &&
      ids.containsAll(o.ids);

  /// Native matches services (and ids); with ids only the core also matches them exactly.
  bool wants(String id) => services.isNotEmpty || ids.contains(id);
}

/// The one native registration (B-CN-11): one filter at a time, shared by the calls with that
/// filter; native calls run one at a time.
final class _SystemEvents {
  /// Every call listened to, from its listen until it ended.
  final List<_Call> _open = [];

  /// The calls in the registration; all have the same filter.
  final List<_Call> _joined = [];
  StreamSubscription<PlatformSystemConnectionEvent>? _sub;

  /// The native start of the current registration; null when there is none.
  Future<void>? _start;

  /// Whether native has a registration to stop (a start succeeded and no stop since).
  bool _registered = false;

  /// The native call in flight (start or stop), chained. Null until the first one, so no future
  /// is created outside the zone of the listener that uses it (fake time).
  Future<void>? _calls;
  bool _disposed = false;

  void listen(_Call c) {
    c
      ..core = this
      ..ended = false
      ..listens += 1;
    _open.add(c);
    unawaited(_listen(c));
  }

  Future<void> _listen(_Call c) async {
    final listen = c.listens;
    bool gone() => c.ended || c.listens != listen || _disposed;
    // Registered first, so a power-off while it is still starting ends it too (B-AD-3).
    c.unregister = onPowerOff(
      () => end(c, error: const BlePoweredOff(message: 'Bluetooth turned off')),
    );
    try {
      final p = await corePlatform();
      final caps = await BleAdapter.instance.capabilities();
      requireSupported(caps.systemConnectionEvents, 'systemConnectionEvents');
      if (c.services.isEmpty && c.ids.isEmpty) {
        throw const BleInvalidArgument(message: 'systemConnectionEvents needs services or ids');
      }
      if (gone()) return;
      if (_joined.isNotEmpty && !_joined.first.sameFilter(c)) {
        throw const BleInvalidState(
          message: 'systemConnectionEvents is already active with another filter',
        );
      }
      _joined.add(c);
      await requireRadio();
      if (gone()) return;
      _sub ??= p.systemConnectionEvents.listen(
        _onEvent,
        onError: (Object e) => _failAll(_error(e)),
        onDone: () => _failAll(
          const BleUnknownError(message: 'The native system connection event stream ended'),
        ),
      );
      await (_start ??= _startNative(p, c.services.toList(), c.ids.toList()));
    } catch (e) {
      if (!gone()) end(c, error: _error(e));
    }
  }

  Future<void> _startNative(BlePlatform p, List<String> services, List<String> ids) {
    late final Future<void> start;
    start = _serial(() async {
      coreLogger.log(
        BleLogLevel.debug,
        _category,
        () => 'startSystemConnectionEvents $services $ids',
      );
      try {
        await p.startSystemConnectionEvents(services, ids);
        _registered = true;
      } catch (_) {
        // Every call awaiting it ends with the error; the next listen starts anew.
        if (identical(_start, start)) _start = null;
        rethrow;
      }
    });
    return start;
  }

  void _onEvent(PlatformSystemConnectionEvent e) {
    final event = systemConnectionEventFromPlatform(e);
    for (final c in [..._joined]) {
      if (!c.ended && c.wants(e.deviceId)) c.controller.add(event);
    }
  }

  /// The native stream failed or ended: every call ends with [error].
  void _failAll(BleException error) {
    for (final c in [..._open]) {
      end(c, error: error);
    }
  }

  /// Ends [c] once: an [error] is its last event, then it closes. Not waited for: when the
  /// registration has no call left, native is stopped (after the calls before it); a failed stop
  /// is logged at warning.
  void end(_Call c, {BleException? error}) {
    if (c.ended || !_open.contains(c)) return;
    c
      ..ended = true
      ..core = null;
    c.unregister?.call();
    _open.remove(c);
    if (_joined.remove(c) && _joined.isEmpty) _stopNative();
    if (error != null) {
      coreLogger.log(
        BleLogLevel.warning,
        _category,
        () => 'systemConnectionEvents failed',
        error: error,
      );
      c.controller.addError(error);
      unawaited(c.controller.close());
    }
  }

  void _stopNative() {
    unawaited(_sub?.cancel());
    _sub = null;
    if (_start == null) return; // never started, or the start failed
    _start = null;
    unawaited(
      _serial(() async {
        if (_disposed || !_registered) return;
        _registered = false;
        coreLogger.log(BleLogLevel.debug, _category, () => 'stopSystemConnectionEvents');
        try {
          await (await corePlatform()).stopSystemConnectionEvents();
        } catch (e) {
          coreLogger.log(
            BleLogLevel.warning,
            _category,
            () => 'stopSystemConnectionEvents failed',
            error: toBleException(e, const ErrorContext(operation: 'stopSystemConnectionEvents')),
          );
        }
      }).catchError((_) {}),
    );
  }

  /// Runs [call] after the native calls before it.
  Future<void> _serial(Future<void> Function() call) {
    final previous = _calls;
    final next = previous == null ? call() : previous.then((_) => call());
    _calls = next.catchError((_) {});
    return next;
  }

  void dispose() {
    _disposed = true;
    for (final c in [..._open]) {
      c
        ..ended = true
        ..core = null;
      c.unregister?.call();
      unawaited(c.controller.close());
    }
    _open.clear();
    _joined.clear();
    unawaited(_sub?.cancel());
  }
}

BleException _error(Object e) =>
    toBleException(e, const ErrorContext(operation: 'systemConnectionEvents'));
