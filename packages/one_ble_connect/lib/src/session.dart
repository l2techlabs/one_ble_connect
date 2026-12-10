import 'dart:async';

import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'adapter.dart';
import 'core/error_mapping.dart';
import 'core/logger.dart';
import 'core/op_queue.dart';
import 'model/connect.dart';
import 'model/enums.dart';
import 'model/errors.dart';
import 'model/identifiers.dart';

/// A connection to one device (api.md §4), from `BleCentral.connect` until it is `closed`.
///
/// GATT operations, MTU, discovery results and security arrive with T-207..T-212.
final class BleSession {
  BleSession._(this._core, this.deviceId, this._options);

  final _Sessions _core;

  /// The device.
  final DeviceId deviceId;

  final ConnectOptions _options;
  SessionState _state = SessionState.connecting;
  // Closed with the session (_close) or by resetSessions.
  // ignore: close_sinks
  final StreamController<SessionState> _changes = StreamController.broadcast(sync: true);
  final Completer<void> _closed = Completer<void>();

  /// The initial attempt, shared by concurrent `connect` calls (B-CN-1).
  late Future<BleSession> _attempt;

  /// Completed with an error to end the pending attempt: cancel, timeout, power-off, link drop.
  final Completer<Never> _abort = Completer<Never>()..future.ignore();

  /// The native connect completed: a `disconnected` event now means the link dropped.
  bool _linkUp = false;
  Timer? _timer;
  void Function()? _unregister;
  int _mtu = 23;
  List<PlatformService>? _services;

  /// Dropped by [resetSessions]: no native call and no state change follows.
  bool _disposed = false;

  /// Every native GATT call of the session, the post-connect MTU request and discovery first.
  late final OpQueue _queue = OpQueue(
    deviceId: deviceId,
    timeout: _options.operationTimeout,
    onFatalTimeout: (e) => _core._timedOut(this, e),
  );

  /// The state: the current one first to each listener, then every change (B-CN-5). Broadcast.
  /// Completes after `closed`; a listener after that gets `closed`, then done.
  Stream<SessionState> get states => Stream.multi((controller) {
    controller.add(_state);
    if (_state == SessionState.closed) {
      unawaited(controller.close());
      return;
    }
    final sub = _changes.stream.listen(controller.add, onDone: controller.close);
    // Not awaited: cancelling after the source's done returns a future that never completes, and
    // the done event of this listener would wait for it.
    controller.onCancel = () => unawaited(sub.cancel());
  }, isBroadcast: true);

  /// The current state.
  SessionState get state => _state;

  /// Ends the session; completes when it is `closed` (B-CN-8). Idempotent: later and concurrent
  /// calls share the first one, after `closed` it completes at once. Never throws: a native
  /// failure is logged and the session still closes. On a session still connecting, the pending
  /// `connect` throws [BleCancelled]. Running and queued operations fail with [BleDisconnected]
  /// when the session closes; none starts while it disconnects (B-Q-4).
  ///
  /// TODO(T-211): ends reconnect attempts.
  Future<void> disconnect() => _core.disconnect(this);
}

const String _category = 'session';

/// What the core asks for after connect (D-4).
const int _mtuRequest = 517;

/// How long a failed reply waits for the `disconnected` event of its link drop.
const Duration _dropGrace = Duration(milliseconds: 500);

_Sessions _sessions = _Sessions();

/// `BleCentral.connect`.
@internal
Future<BleSession> connectSession(DeviceId id, ConnectOptions options) =>
    _sessions.connect(id, options);

/// `BleCentral.cancelConnect`.
@internal
Future<void> cancelSession(DeviceId id) => _sessions.cancel(id);

/// `BleCentral.sessions`.
@internal
List<BleSession> openSessions() => List.unmodifiable(_sessions.open.values);

/// The MTU after the post-connect request of [s] (23 until one succeeded). For T-212a.
@internal
int negotiatedMtu(BleSession s) => s._mtu;

/// The raw discovery result of `connect` for [s] (null with `discover: false`). For T-208a.
@internal
List<PlatformService>? discoveredServices(BleSession s) => s._services;

/// The operation queue of [s] (T-207). For the GATT operations of T-208b.. and for tests.
@internal
OpQueue sessionQueue(BleSession s) => s._queue;

/// Back to no sessions: every session is dropped without a native call (the fake or the new
/// isolate's `initialize` closes native links), also one whose MTU request or discovery is pending;
/// a pending `connect` never completes.
@internal
void resetSessions() {
  _sessions.dispose();
  _sessions = _Sessions();
}

/// A native failure of the post-connect MTU request or discovery (not a link drop or a timeout).
final class _Failed {
  const _Failed(this.error);
  final BleException error;
}

final class _Sessions {
  /// Open sessions: connecting, connected or disconnecting.
  final Map<DeviceId, BleSession> open = {};
  StreamSubscription<PlatformConnectionEvent>? _events;

  void _log(BleLogLevel l, BleSession s, String Function() m, {Object? error}) =>
      coreLogger.log(l, _category, m, deviceId: s.deviceId, error: error);

  Future<BleSession> connect(DeviceId id, ConnectOptions options) async {
    // B-CN-1: one session per device. A disconnecting one, or a connecting one whose attempt is
    // already aborted (cancel, disconnect, timeout, power-off), is ending: wait for it.
    for (var s = open[id]; s != null; s = open[id]) {
      if (s._state == SessionState.disconnecting ||
          (s._state == SessionState.connecting && s._abort.isCompleted)) {
        await s._closed.future;
        continue;
      }
      if (!identical(options, s._options)) {
        _log(BleLogLevel.info, s, () => 'connect: session already open; these options are ignored');
      }
      return s._attempt;
    }
    // Only the options of a new session are used, so only those are checked.
    if (options.timeout <= Duration.zero || options.operationTimeout <= Duration.zero) {
      throw BleInvalidArgument(
        message:
            'ConnectOptions.timeout and operationTimeout must be positive '
            '(got ${options.timeout}, ${options.operationTimeout})',
      );
    }
    final s = open[id] = BleSession._(this, id, options);
    return s._attempt = _connect(s);
  }

  Future<BleSession> _connect(BleSession s) async {
    final id = s.deviceId;
    final o = s._options;
    s._unregister = onPowerOff(() => _powerOff(s));
    // B-CN-3: the initial attempt is bounded by the timeout, whatever the reconnect policy.
    s._timer = Timer(
      o.timeout,
      () => _abort(
        s,
        BleTimeout(
          operation: BleTimeoutOperation.connect,
          after: o.timeout,
          message: 'connect to ${id.value} timed out after ${o.timeout}',
        ),
      ),
    );
    BlePlatform? release; // the platform to cancel / close the native attempt on
    try {
      final p = await _race(s, corePlatform());
      _events ??= p.connectionEvents.listen(
        _onEvent,
        onError: (Object e) => coreLogger.log(
          BleLogLevel.warning,
          'central',
          () => 'connection event stream failed',
          error: e,
        ),
      );
      await _race(s, requireRadio());
      _log(BleLogLevel.debug, s, () => 'connect (${o.reconnect.runtimeType})');
      release = p;
      // TODO(T-211): ReconnectPolicy.system uses autoConnect for later attempts only.
      final link = p.connect(id.value, PlatformConnectOptions(autoConnect: false));
      await _race(
        s,
        link.catchError((Object e) {
          release = null; // the native attempt ended by itself
          throw _linkError(s, _map(s, 'connect', e, BleTimeoutOperation.connect));
        }),
      );
      s._timer?.cancel();
      s._linkUp = true;
      // The MTU request and the discovery are the session's first queued operation, held as one
      // (B-Q-1, B-Q-6): nothing queued meanwhile runs before the session is set up. An MTU request
      // that timed out may still be pending natively; the queue sends the discovery only once
      // native settled it, or treats it as a fatal timeout at its hard cap (OpQueue).
      if (o.requestMtu || o.discover) {
        await _race(
          s,
          s._queue.hold((steps) async {
            if (o.requestMtu) {
              try {
                s._mtu = await _step(
                  s,
                  steps.run(
                    'requestMtu',
                    () => p.requestMtu(id.value, _mtuRequest),
                    timeoutOperation: BleTimeoutOperation.mtu,
                    fatalTimeout: false,
                  ),
                );
                _log(BleLogLevel.debug, s, () => 'MTU ${s._mtu}');
              } on _Failed catch (f) {
                // D-23, B-Q-2: a failure or a timeout is not fatal; the MTU stays 23.
                _log(
                  BleLogLevel.warning,
                  s,
                  () => 'requestMtu failed; connect goes on',
                  error: f.error,
                );
              }
            }
            if (o.discover) {
              try {
                s._services = await _step(
                  s,
                  steps.run(
                    'discoverServices',
                    () => p.discoverServices(id.value),
                    timeoutOperation: BleTimeoutOperation.discover,
                  ),
                );
              } on _Failed catch (f) {
                throw f.error;
              }
            }
          }),
        );
      }
      // An abort that landed after the last reply, before this point, is not lost (B-CN-8).
      if (s._abort.isCompleted) await s._abort.future;
      _set(s, SessionState.connected);
      return s;
    } catch (e) {
      // resetSessions ended the queue: nothing follows, the connect stays pending.
      if (s._disposed) return Completer<BleSession>().future;
      final error = e is BleException ? e : _map(s, 'connect', e, null);
      s._timer?.cancel();
      final level = error is BleCancelled ? BleLogLevel.info : BleLogLevel.warning;
      _log(level, s, () => 'connect failed', error: error);
      if (release case final p?) await _release(p, s);
      _close(s);
      throw error;
    }
  }

  /// The MTU request or the discovery step [f] of the attempt, bounded by `operationTimeout`
  /// (D-20). A native failure or a timeout is a [_Failed]; a fatal timeout also aborts the attempt
  /// ([_timedOut]). A drop is a [BleConnectionFailed] (B-CN-2, B-CN-3). After [resetSessions] it
  /// never completes: nothing more happens for that session.
  Future<T> _step<T>(BleSession s, Future<T> f) => _race(
    s,
    f.catchError((Object e) {
      if (s._disposed) return Completer<T>().future;
      final error = _linkError(s, e is BleException ? e : _map(s, 'connect', e, null));
      if (error is! BleConnectionFailed) throw _Failed(error);
      // The link dropped: the drop decides (B-CN-3). The `disconnected` event carries the
      // native status. Native sends it first; should the reply still win the race to Dart,
      // wait a moment for it.
      final grace = Timer(_dropGrace, () => _abort(s, error));
      return s._abort.future.whenComplete(grace.cancel);
    }),
  );

  /// A fatal GATT timeout (B-Q-2): the attempt fails, a connected session disconnects.
  void _timedOut(BleSession s, BleTimeout error) {
    if (s._disposed) return;
    switch (s._state) {
      case SessionState.connecting:
        _abort(s, error);
      case SessionState.connected:
        // TODO(T-211): the reconnect policy applies after the disconnect.
        _log(BleLogLevel.warning, s, () => 'operation timed out: disconnecting', error: error);
        unawaited(disconnect(s));
      default:
        break;
    }
  }

  /// [f], unless the attempt is aborted first.
  Future<T> _race<T>(BleSession s, Future<T> f) => Future.any([f, s._abort.future]);

  void _abort(BleSession s, BleException error) {
    if (s._disposed || s._state != SessionState.connecting || s._abort.isCompleted) return;
    // The attempt ends: a post-connect step may still be pending natively, send nothing more.
    s._queue.stop();
    s._abort.completeError(error);
  }

  BleException _map(BleSession s, String operation, Object e, BleTimeoutOperation? op) =>
      toBleException(
        e,
        // No `timeout`: a native timeout ran on native's own bound (ErrorContext.timeout).
        ErrorContext(operation: operation, deviceId: s.deviceId, timeoutOperation: op),
      );

  /// A link that went down before `connect` completed is a [BleConnectionFailed] (B-CN-3).
  BleException _linkError(BleSession s, BleException e) => e is BleDisconnected
      ? BleConnectionFailed(
          id: s.deviceId,
          message: e.message,
          nativeCode: e.nativeCode,
          nativeDetails: e.nativeDetails,
        )
      : e;

  /// Native disconnect: cancels a pending attempt or closes the link. A failure is logged.
  Future<void> _release(BlePlatform p, BleSession s) async {
    if (s._disposed) return;
    try {
      _log(BleLogLevel.debug, s, () => 'disconnect (native)');
      await p.disconnect(s.deviceId.value);
    } catch (e) {
      _log(
        BleLogLevel.warning,
        s,
        () => 'native disconnect failed',
        error: _map(s, 'disconnect', e, null),
      );
    }
  }

  void _onEvent(PlatformConnectionEvent e) {
    if (e.state != PlatformConnectionState.disconnected) return; // calls drive the other states
    final s = open[DeviceId(e.deviceId)];
    if (s == null) return;
    final details = e.error;
    switch (s._state) {
      case SessionState.connecting when s._linkUp:
        _abort(
          s,
          BleConnectionFailed(
            id: s.deviceId,
            message: 'the link to ${s.deviceId.value} dropped before connect completed',
            nativeCode: details?.nativeCode,
            nativeDetails: details?.nativeName,
          ),
        );
      case SessionState.connected:
        // B-CN-6 `none`. TODO(T-211): backoff / system → reconnecting (pause the queue).
        _log(
          BleLogLevel.info,
          s,
          () => 'disconnected by the peer or the OS (native code ${details?.nativeCode})',
        );
        _close(s);
      default:
        // Before the link is up the connect call reports the outcome (a late event of an earlier,
        // ended attempt lands here too and is ignored); while disconnecting it is our own.
        break;
    }
  }

  /// B-AD-3: a pending attempt fails with BlePoweredOff; a `none` session closes.
  void _powerOff(BleSession s) {
    switch (s._state) {
      case SessionState.connecting:
        _abort(s, const BlePoweredOff(message: 'Bluetooth turned off'));
      case SessionState.connected:
        // TODO(T-211): backoff / system sessions go to reconnecting instead.
        _log(BleLogLevel.info, s, () => 'Bluetooth turned off: closed');
        _close(s);
      default:
        break;
    }
  }

  Future<void> disconnect(BleSession s) async {
    switch (s._state) {
      case SessionState.closed:
        return;
      case SessionState.connecting:
        _abort(s, const BleCancelled(message: 'disconnect() while connecting'));
      case SessionState.disconnecting:
        break;
      case SessionState.connected || SessionState.reconnecting:
        _set(s, SessionState.disconnecting);
        s._queue.stop(); // nothing more is sent; all fail when closed
        await _release(await corePlatform(), s);
        _close(s);
    }
    await s._closed.future;
  }

  Future<void> cancel(DeviceId id) async {
    final s = open[id];
    if (s == null || s._state != SessionState.connecting) return; // B-CN-4: no-op
    _log(BleLogLevel.debug, s, () => 'cancelConnect');
    _abort(s, const BleCancelled(message: 'cancelConnect'));
    await s._closed.future;
  }

  void _set(BleSession s, SessionState state) {
    if (s._changes.isClosed) return;
    s._state = state;
    _log(BleLogLevel.debug, s, () => 'state ${state.name}');
    s._changes.add(state);
  }

  void _close(BleSession s) {
    if (s._state == SessionState.closed) return;
    s._timer?.cancel();
    s._queue.end(BleDisconnected(id: s.deviceId)); // B-Q-4, in order
    s._unregister?.call();
    if (identical(open[s.deviceId], s)) open.remove(s.deviceId);
    _set(s, SessionState.closed);
    unawaited(s._changes.close());
    s._closed.complete();
  }

  void dispose() {
    unawaited(_events?.cancel());
    for (final s in open.values) {
      // First: the queue's end below fails a pending MTU request or discovery, and nothing may
      // follow from that (no native call, the pending connect stays pending).
      s._disposed = true;
      s._timer?.cancel();
      s._queue.end(BleDisconnected(id: s.deviceId));
      s._unregister?.call();
      unawaited(s._changes.close());
    }
    open.clear();
  }
}
