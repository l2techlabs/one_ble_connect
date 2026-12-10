import 'dart:async';
import 'dart:collection';

import '../model/errors.dart';
import '../model/identifiers.dart';
import 'error_mapping.dart';

/// Waits before each busy retry (B-Q-5).
const List<Duration> busyRetryDelays = [
  Duration(milliseconds: 10),
  Duration(milliseconds: 50),
  Duration(milliseconds: 200),
];

/// The shortest hard cap on a native call that timed out without being fatal (see [OpQueue]).
const Duration minSettleCap = Duration(seconds: 5);

/// The zone key under which a hold body runs: the operations whose bodies are running.
final Object _holding = Object();

/// One session's GATT operation queue (behavior.md §5). Internal: the session owns it.
///
/// - B-Q-1: operations run one at a time, FIFO in call order. One native call at a time: the
///   bridge allows one GATT call per device (ble_api.dart).
/// - B-Q-2: each native call has its own timeout (the queue default or a per-call override), which
///   starts when the call is sent. A timeout fails the operation with [BleTimeout]. Unless the
///   operation says otherwise (`fatalTimeout: false`: `requestMtu`), the queue then sends nothing
///   more and reports the timeout to [onFatalTimeout] once the operation ended; the session
///   disconnects and [end]s the queue. A timeout native reports itself is fatal the same way: the
///   late reply may still arrive on the link.
///   A non-fatal timeout fails the caller at once, but the call may still be pending natively, so
///   the queue keeps its slot (no next native call, in this or a later operation) until native
///   settles it. If native has not settled it after a hard cap of max(2 × the call's timeout,
///   [minSettleCap]) from when it was sent, the native side is stuck: the queue treats it as a
///   fatal timeout (the session disconnects). [end] still fails everything at once.
///   `bond` (T-212b) may opt out of the wait: no GATT callback is pending for it. Add an option
///   for that then.
/// - B-Q-3: a failure (not a timeout) fails only that operation.
/// - B-Q-4: [end] fails the running and every queued operation, in order; later ones fail at once.
/// - B-Q-5: a busy failure is retried after [busyRetryDelays], then fails with [BleBusy]. Each
///   attempt has its own timeout.
/// - B-Q-6: [hold] keeps the queue for a whole body that sends several steps, one after another.
///   [run] or [hold] on the same queue inside a body is a [BleInvalidState] (it would wait for
///   the body forever).
/// - B-CN-7: while [pause]d nothing starts; queued operations wait (their timeouts start later).
///
/// Every error is a [BleException] (B-ER-1). No timer outlives an ended queue.
///
/// TODO(T-211): reconnect needs a non-terminal "fail the pending operations, clear [stop]" (the
/// link dropped, the session goes on); today [end] is terminal and [stop] is never cleared.
final class OpQueue {
  /// A queue for [deviceId] with the default per-call [timeout].
  OpQueue({required this.deviceId, required this.timeout, required this.onFatalTimeout});

  /// The device, for errors.
  final DeviceId deviceId;

  /// The default timeout of each native call (`ConnectOptions.operationTimeout`).
  final Duration timeout;

  /// Called at most once: after an operation that had a fatal timeout ended, or when a call that
  /// timed out without being fatal hit its hard cap.
  final void Function(BleTimeout error) onFatalTimeout;

  final Queue<_Op<Object?>> _waiting = Queue();
  _Op<Object?>? _running;
  bool _paused = false;
  bool _stopped = false; // after a fatal timeout or [stop]
  bool _reported = false;
  BleException? _ended;

  /// A native call that timed out without being fatal and has not settled yet: completes when it
  /// does. Its hard-cap timer is [_cap].
  Completer<void>? _unsettled;
  Timer? _cap;

  /// Queues one native [call] named [operation] (a BlePlatform method, for errors).
  Future<T> run<T>(
    String operation,
    Future<T> Function() call, {
    required BleTimeoutOperation timeoutOperation,
    Duration? timeout,
    bool fatalTimeout = true,
  }) {
    if (_ended case final e?) return Future.error(e);
    if (timeout != null && timeout <= Duration.zero) {
      return Future.error(BleInvalidArgument(message: 'timeout must be positive (got $timeout)'));
    }
    return hold(
      (steps) => steps.run(
        operation,
        call,
        timeoutOperation: timeoutOperation,
        timeout: timeout,
        fatalTimeout: fatalTimeout,
      ),
    );
  }

  /// Queues [body], which holds the queue until it completes and sends its native calls through
  /// `steps`, one after another (B-Q-6). Its result is the operation's result.
  Future<T> hold<T>(Future<T> Function(OpSteps steps) body) {
    if (_ended case final e?) return Future.error(e);
    final inside = Zone.current[_holding] as List<_Op<Object?>>?;
    if (inside != null && inside.any((op) => identical(op.queue, this) && !op.over)) {
      return Future.error(
        const BleInvalidState(
          message: 'an operation of this session was called inside a held operation of it',
        ),
      );
    }
    final op = _Op<T>(this, body, [...?inside]);
    _waiting.add(op);
    _next();
    return op.done.future;
  }

  /// Starts nothing until [resume]; the running operation goes on.
  void pause() => _paused = true;

  /// Starts queued operations again.
  void resume() {
    _paused = false;
    _next();
  }

  /// Sends nothing more (the session is disconnecting): queued operations wait for [end], the
  /// running body's next steps fail with [BleDisconnected].
  void stop() => _stopped = true;

  /// Fails the running and every queued operation with [error], in order, and every later one at
  /// once. Idempotent.
  void end(BleException error) {
    if (_ended != null) return;
    _ended = error;
    _cap?.cancel();
    final running = _running;
    _running = null;
    if (running != null) {
      running.fail(error);
      running.cancelWait?.call();
    }
    while (_waiting.isNotEmpty) {
      _waiting.removeFirst().fail(error);
    }
  }

  void _reportFatal(BleTimeout t) {
    _stopped = true;
    if (_reported || _ended != null) return;
    _reported = true;
    onFatalTimeout(t);
  }

  /// Keeps the slot until [native], sent [after] ago, settles, bounded by the hard cap.
  void _holdUntilSettled(Future<Object?> native, Duration after, BleTimeout error) {
    final settled = _unsettled = Completer<void>();
    final cap = after * 2 < minSettleCap ? minSettleCap : after * 2;
    _cap = Timer(
      cap - after,
      () => _reportFatal(
        BleTimeout(
          operation: error.operation,
          after: cap,
          message: '${error.message}; native did not settle it within $cap',
        ),
      ),
    );
    void done() {
      if (!identical(_unsettled, settled)) return;
      _cap?.cancel();
      _cap = null;
      _unsettled = null;
      settled.complete();
    }

    unawaited(native.then((_) => done(), onError: (Object _) => done()));
  }

  void _next() {
    if (_running != null || _paused || _stopped || _ended != null || _waiting.isEmpty) return;
    final op = _running = _waiting.removeFirst();
    final steps = OpSteps._(this, op);
    // A body that ended with a step still in flight (it stopped waiting for it) keeps the slot
    // until that step ends: one native call at a time.
    unawaited(
      op.start(steps).then((_) => steps._idle).whenComplete(() {
        if (!identical(_running, op)) return; // ended meanwhile
        _running = null;
        if (op.fatal case final t?) _reportFatal(t);
        _next();
      }),
    );
  }
}

/// Sends the native calls of one queued operation, one after another.
final class OpSteps {
  OpSteps._(this._q, this._op);

  final OpQueue _q;
  final _Op<Object?> _op;

  /// Completes when the step in flight ends; null when none is.
  Completer<void>? _flight;

  Future<void> get _idle => _flight?.future ?? Future.value();

  /// Sends [call], bounded by [timeout] (default: the queue's), retried on busy (B-Q-5). It is sent
  /// once an earlier native call that timed out has settled (see [OpQueue]); its timeout starts
  /// then. After a fatal timeout, a [OpQueue.stop] or the end of the queue it fails with
  /// [BleDisconnected] or the end error, without a native call. Throws [StateError] while another
  /// step of this operation is in flight: steps run one after another.
  Future<T> run<T>(
    String operation,
    Future<T> Function() call, {
    required BleTimeoutOperation timeoutOperation,
    Duration? timeout,
    bool fatalTimeout = true,
  }) async {
    if (_flight != null) throw StateError('a step is in flight: steps run one after another');
    _check();
    if (timeout != null && timeout <= Duration.zero) {
      throw BleInvalidArgument(message: 'timeout must be positive (got $timeout)');
    }
    final flight = _flight = Completer<void>();
    try {
      return await _run(operation, call, timeoutOperation, timeout ?? _q.timeout, fatalTimeout);
    } finally {
      _flight = null;
      flight.complete();
    }
  }

  Future<T> _run<T>(
    String operation,
    Future<T> Function() call,
    BleTimeoutOperation timeoutOperation,
    Duration after,
    bool fatalTimeout,
  ) async {
    // A native timeout ran on native's own bound, which the core does not know: `after` is zero.
    final context = ErrorContext(
      operation: operation,
      deviceId: _q.deviceId,
      timeoutOperation: timeoutOperation,
    );
    for (var attempt = 0; ; attempt++) {
      for (var u = _q._unsettled; u != null; u = _q._unsettled) {
        _check();
        final settled = u.future;
        await _wait<void>(null, (complete, _) {
          unawaited(settled.then(complete));
          return null;
        });
      }
      _check();
      try {
        return await _wait<T>(after, (complete, fail) {
          final native = Future.sync(call);
          unawaited(
            native.then(
              complete,
              onError: (Object e) {
                final error = toBleException(e, context);
                if (error is BleTimeout && fatalTimeout) _op.fatal ??= error;
                fail(error);
              },
            ),
          );
          return () {
            final error = BleTimeout(
              operation: timeoutOperation,
              after: after,
              message: '$operation of ${_q.deviceId.value} timed out after $after',
            );
            if (fatalTimeout) {
              _op.fatal ??= error;
            } else {
              _q._holdUntilSettled(native, after, error);
            }
            fail(error);
          };
        });
      } on BleBusy {
        if (attempt == busyRetryDelays.length) rethrow;
      }
      await _wait<void>(
        busyRetryDelays[attempt],
        (complete, _) =>
            () => complete(null),
      );
    }
  }

  void _check() {
    if (_q._ended case final e?) throw e;
    if (_op.fatal != null || _q._stopped) throw BleDisconnected(id: _q.deviceId);
  }

  /// Waits for what [start] begins, or [after] (then its returned callback runs; no timer when
  /// [after] is null), or the end of the queue. No timer outlives it.
  Future<T> _wait<T>(
    Duration? after,
    void Function()? Function(void Function(T) complete, void Function(BleException) fail) start,
  ) {
    final result = Completer<T>();
    Timer? timer;
    void settle(void Function() f) {
      if (result.isCompleted) return;
      timer?.cancel();
      _op.cancelWait = null;
      f();
    }

    final onTimer = start(
      (v) => settle(() => result.complete(v)),
      (e) => settle(() => result.completeError(e)),
    );
    if (after != null && onTimer != null) timer = Timer(after, () => settle(onTimer));
    _op.cancelWait = () => settle(() => result.completeError(_q._ended!));
    return result.future;
  }
}

final class _Op<T> {
  _Op(this.queue, this.body, this.outer);

  final OpQueue queue;
  final Future<T> Function(OpSteps steps) body;

  /// The held operations this one was called inside of (other queues'), for the zone.
  final List<_Op<Object?>> outer;
  final Completer<T> done = Completer<T>();

  /// Its body returned or it failed: a call from its zone is no longer inside it.
  bool get over => done.isCompleted;

  /// Set by a fatal timeout of one of its steps.
  BleTimeout? fatal;

  /// Ends the current wait (native call, busy delay or an unsettled call) with the end error.
  void Function()? cancelWait;

  Future<void> start(OpSteps steps) async {
    try {
      final v = await runZoned(
        () => body(steps),
        zoneValues: {
          _holding: [...outer, this],
        },
      );
      if (!done.isCompleted) done.complete(v);
    } catch (e, s) {
      fail(e is BleException ? e : toBleException(e, const ErrorContext(operation: 'queue')), s);
    }
  }

  void fail(BleException error, [StackTrace? s]) {
    if (!done.isCompleted) done.completeError(error, s);
  }
}
