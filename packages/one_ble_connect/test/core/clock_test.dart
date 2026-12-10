import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/clock.dart';

void main() {
  tearDown(CoreClock.reset);

  test('now() comes from the injected clock', () {
    fakeAsync((async) {
      CoreClock.now = () => async.getClock(DateTime.utc(2026, 12, 10)).now();
      expect(CoreClock.now(), DateTime.utc(2026, 12, 10));
      async.elapse(const Duration(minutes: 3));
      expect(CoreClock.now(), DateTime.utc(2026, 12, 10, 0, 3));
    });
  });

  test('reset restores the system clock', () {
    CoreClock.now = () => DateTime.utc(2000);
    CoreClock.reset();
    expect(CoreClock.now().year, greaterThan(2025));
  });

  group('withTimeout', () {
    BleTimeout timeout() =>
        const BleTimeout(operation: BleTimeoutOperation.read, after: Duration(seconds: 10));

    test('fires exactly at the duration, not a microsecond before', () {
      fakeAsync((async) {
        final never = Completer<int>();
        Object? error;
        unawaited(
          withTimeout(never.future, const Duration(seconds: 10), timeout).catchError((Object e) {
            error = e;
            return 0;
          }),
        );
        async.elapse(const Duration(seconds: 10) - const Duration(microseconds: 1));
        expect(error, isNull);
        async.elapse(const Duration(microseconds: 1));
        expect(error, isA<BleTimeout>());
      });
    });

    test('completes with the value when it arrives first, and cancels the timer', () {
      fakeAsync((async) {
        final c = Completer<int>();
        int? value;
        unawaited(
          withTimeout(c.future, const Duration(seconds: 10), timeout).then((v) => value = v),
        );
        async.elapse(const Duration(seconds: 3));
        c.complete(7);
        async.flushMicrotasks();
        expect(value, 7);
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('passes through the operation error', () {
      fakeAsync((async) {
        Object? error;
        unawaited(
          withTimeout<int>(
            Future.error(const BleBusy()),
            const Duration(seconds: 1),
            timeout,
          ).catchError((Object e) {
            error = e;
            return 0;
          }),
        );
        async.flushMicrotasks();
        expect(error, isA<BleBusy>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('a late completion after the timeout is ignored', () {
      fakeAsync((async) {
        final c = Completer<int>();
        final results = <Object>[];
        unawaited(
          withTimeout(
            c.future,
            const Duration(seconds: 1),
            timeout,
          ).then(results.add, onError: results.add),
        );
        async.elapse(const Duration(seconds: 1));
        c.complete(5);
        async.flushMicrotasks();
        expect(results, [isA<BleTimeout>()]);
      });
    });
  });

  test('a late error after the timeout is swallowed (no unhandled error)', () {
    fakeAsync((async) {
      final c = Completer<int>();
      final results = <Object>[];
      unawaited(
        withTimeout(
          c.future,
          const Duration(seconds: 1),
          () => const BleBusy(),
        ).then(results.add, onError: results.add),
      );
      async.elapse(const Duration(seconds: 1));
      c.completeError(StateError('late'));
      async.flushMicrotasks();
      expect(results, [isA<BleBusy>()]);
    });
  });

  test('if onTimeout throws, the result fails with that error', () {
    fakeAsync((async) {
      Object? error;
      unawaited(
        withTimeout<int>(
          Completer<int>().future,
          const Duration(seconds: 1),
          () => throw StateError('x'),
        ).catchError((Object e) {
          error = e;
          return 0;
        }),
      );
      async.elapse(const Duration(seconds: 1));
      expect(error, isA<StateError>());
    });
  });

  test('delay waits exactly on the fake clock', () {
    fakeAsync((async) {
      var done = false;
      unawaited(delay(const Duration(milliseconds: 200)).then((_) => done = true));
      async.elapse(const Duration(milliseconds: 199));
      expect(done, isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(done, isTrue);
    });
  });
}
