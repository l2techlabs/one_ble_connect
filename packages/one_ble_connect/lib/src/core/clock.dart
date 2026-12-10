import 'dart:async';

import '../model/errors.dart';

/// The core's only source of wall-clock time (api.md §10). Timeouts and delays use Dart [Timer]s,
/// which `fake_async` controls; timestamps use [CoreClock.now], which tests replace.
abstract final class CoreClock {
  /// Current time. The testing package and core tests replace it.
  static DateTime Function() now = DateTime.now;

  /// Restores the system clock.
  static void reset() => now = DateTime.now;
}

/// Completes like [future], or fails with [onTimeout] after exactly [after]. A completion that
/// arrives after the timeout is ignored. The timer is cancelled when [future] completes first.
/// A timeout does not cancel the underlying operation; the caller must do that.
Future<T> withTimeout<T>(Future<T> future, Duration after, BleException Function() onTimeout) {
  final result = Completer<T>();
  final timer = Timer(after, () {
    if (result.isCompleted) return;
    try {
      result.completeError(onTimeout(), StackTrace.current);
    } catch (error, stack) {
      result.completeError(error, stack);
    }
  });
  unawaited(
    future.then(
      (value) {
        timer.cancel();
        if (!result.isCompleted) result.complete(value);
      },
      onError: (Object error, StackTrace stack) {
        timer.cancel();
        if (!result.isCompleted) result.completeError(error, stack);
      },
    ),
  );
  return result.future;
}

/// Waits [duration] on a [Timer] (fake-time aware). Not cancellable; reconnect backoff (T-211)
/// needs a cancellable variant.
Future<void> delay(Duration duration) {
  final done = Completer<void>();
  Timer(duration, done.complete);
  return done.future;
}
