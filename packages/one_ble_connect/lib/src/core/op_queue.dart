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

/// One session's GATT operation queue (behavior.md §5). Internal: the session owns it.
///
/// - B-Q-1: operations run one at a time, FIFO in call order.
/// - B-Q-2: each native call has its own timeout (the queue default or a per-call override), which
///   starts when the call is sent. A timeout fails the operation with [BleTimeout]. Unless the
///   operation says otherwise (`fatalTimeout: false`: `requestMtu`, `bond`), the queue then sends
///   nothing more and reports the timeout to [onFatalTimeout] once the operation ended; the
///   session disconnects and [end]s the queue. A timeout native reports itself is not fatal:
///   native has nothing pending then.
/// - B-Q-3: a failure (not a timeout) fails only that operation.
/// - B-Q-4: [end] fails the running and every queued operation, in order; later ones fail at once.
/// - B-Q-5: a busy failure is retried after [busyRetryDelays], then fails with [BleBusy].
/// - B-Q-6: [hold] keeps the queue for a whole body that sends several steps.
/// - B-CN-7: while [pause]d nothing starts; queued operations wait (their timeouts start later).
///
/// Every error is a [BleException] (B-ER-1). No timer outlives an ended queue.
final class OpQueue {
  /// A queue for [deviceId] with the default per-call [timeout].
  OpQueue({required this.deviceId, required this.timeout, required this.onFatalTimeout});

  /// The device, for errors.
  final DeviceId deviceId;

  /// The default timeout of each native call (`ConnectOptions.operationTimeout`).
  final Duration timeout;

  /// Called once when an operation ended after a fatal timeout.
  final void Function(BleTimeout error) onFatalTimeout;

  final Queue<_Op<Object?>> _waiting = Queue();
  _Op<Object?>? _running;
  bool _paused = false;
  bool _stopped = false; // after a fatal timeout
  BleException? _ended;

  /// Queues one native [call] named [operation] (a BlePlatform method, for errors).
  Future<T> run<T>(
    String operation,
    Future<T> Function() call, {
    required BleTimeoutOperation timeoutOperation,
    Duration? timeout,
    bool fatalTimeout = true,
  }) {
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
  /// `steps` (B-Q-6). Its result is the operation's result.
  Future<T> hold<T>(Future<T> Function(OpSteps steps) body) {
    if (_ended case final e?) return Future.error(e);
    final op = _Op<T>(body);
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

  /// Fails the running and every queued operation with [error], in order, and every later one at
  /// once. Idempotent.
  void end(BleException error) {
    if (_ended != null) return;
    _ended = error;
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

  void _next() {
    if (_running != null || _paused || _stopped || _ended != null || _waiting.isEmpty) return;
    final op = _running = _waiting.removeFirst();
    unawaited(
      op.start(OpSteps._(this, op)).whenComplete(() {
        if (!identical(_running, op)) return; // ended meanwhile
        _running = null;
        if (op.fatal case final t?) {
          _stopped = true;
          onFatalTimeout(t);
        }
        _next();
      }),
    );
  }
}

/// Sends the native calls of one queued operation.
final class OpSteps {
  OpSteps._(this._q, this._op);

  final OpQueue _q;
  final _Op<Object?> _op;

  /// Sends [call] now, bounded by [timeout] (default: the queue's), retried on busy (B-Q-5).
  /// After a fatal timeout or the end of the queue it fails at once with [BleDisconnected] or
  /// the end error, without a native call.
  Future<T> run<T>(
    String operation,
    Future<T> Function() call, {
    required BleTimeoutOperation timeoutOperation,
    Duration? timeout,
    bool fatalTimeout = true,
  }) async {
    final after = timeout ?? _q.timeout;
    final context = ErrorContext(
      operation: operation,
      deviceId: _q.deviceId,
      timeoutOperation: timeoutOperation,
      timeout: after,
    );
    for (var attempt = 0; ; attempt++) {
      _check();
      try {
        return await _wait<T>(after, (complete, fail) {
          unawaited(
            Future.sync(
              call,
            ).then(complete, onError: (Object e) => fail(toBleException(e, context))),
          );
          return () {
            final error = BleTimeout(
              operation: timeoutOperation,
              after: after,
              message: '$operation of ${_q.deviceId.value} timed out after $after',
            );
            if (fatalTimeout) _op.fatal ??= error;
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
    if (_op.fatal != null) throw BleDisconnected(id: _q.deviceId);
  }

  /// Waits for what [start] begins, or [after] (then its returned callback runs), or the end of
  /// the queue. No timer outlives it.
  Future<T> _wait<T>(
    Duration after,
    void Function() Function(void Function(T) complete, void Function(BleException) fail) start,
  ) {
    final result = Completer<T>();
    late final Timer timer;
    void settle(void Function() f) {
      if (result.isCompleted) return;
      timer.cancel();
      _op.cancelWait = null;
      f();
    }

    final onTimer = start(
      (v) => settle(() => result.complete(v)),
      (e) => settle(() => result.completeError(e)),
    );
    timer = Timer(after, () => settle(onTimer));
    _op.cancelWait = () => settle(() => result.completeError(_q._ended!));
    return result.future;
  }
}

final class _Op<T> {
  _Op(this.body);

  final Future<T> Function(OpSteps steps) body;
  final Completer<T> done = Completer<T>();

  /// Set by a fatal timeout of one of its steps.
  BleTimeout? fatal;

  /// Ends the current wait (native call or busy delay) with the end error.
  void Function()? cancelWait;

  Future<void> start(OpSteps steps) async {
    try {
      final v = await body(steps);
      if (!done.isCompleted) done.complete(v);
    } catch (e, s) {
      fail(e is BleException ? e : toBleException(e, const ErrorContext(operation: 'queue')), s);
    }
  }

  void fail(BleException error, [StackTrace? s]) {
    if (!done.isCompleted) done.completeError(error, s);
  }
}
