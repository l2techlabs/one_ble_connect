// The per-session operation queue on its own (T-207): FIFO (B-Q-1), timeouts and their
// exceptions (B-Q-2), failure isolation (B-Q-3), ending in order (B-Q-4), busy retry (B-Q-5),
// holding the queue (B-Q-6), pausing (B-CN-7). The session wiring is in session_test.dart.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/op_queue.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

const DeviceId _id = DeviceId('AA:AA:AA:AA:AA:AA');
const BleTimeoutOperation _read = BleTimeoutOperation.read;

PlatformException _error(PlatformErrorCode code, {int? nativeCode}) => PlatformException(
  code: code.name,
  message: code.name,
  details: PlatformErrorDetails(code: code, nativeCode: nativeCode, nativeDomain: 'gattStack'),
);

/// The outcome of a future, readable inside fake time.
final class _Outcome<T> {
  _Outcome(Future<T> f) {
    // Read through the fields, not awaited.
    // ignore: discarded_futures
    f.then(
      (v) {
        value = v;
        done = true;
      },
      onError: (Object e) {
        error = e;
        done = true;
      },
    );
  }
  T? value;
  Object? error;
  bool done = false;
}

void main() {
  late List<String> log;
  late List<BleTimeout> fatal;
  late OpQueue q;

  setUp(() {
    log = [];
    fatal = [];
    q = OpQueue(deviceId: _id, timeout: const Duration(seconds: 10), onFatalTimeout: fatal.add);
  });

  void timed(void Function(FakeAsync async) body) => fakeAsync((async) {
    body(async);
    async.flushMicrotasks();
    expect(async.pendingTimers, isEmpty, reason: 'no timer left');
  });

  /// A native call that logs its start and completes after [after] with [value].
  Future<T> Function() call<T>(String name, T value, {Duration after = Duration.zero}) => () {
    log.add('start $name');
    return Future.delayed(after, () {
      log.add('end $name');
      return value;
    });
  };

  Future<T> Function() never<T>(String name) => () {
    log.add('start $name');
    return Completer<T>().future;
  };

  group('FIFO (B-Q-1)', () {
    test('50 operations run one at a time and complete in call order', () {
      timed((async) {
        final done = <int>[];
        var running = 0;
        for (var i = 0; i < 50; i++) {
          // Varying latencies: a later op that would be faster still waits its turn.
          unawaited(
            q
                .run('op$i', () async {
                  running++;
                  expect(running, 1, reason: 'one at a time');
                  await Future<void>.delayed(Duration(milliseconds: 50 - i));
                  running--;
                  return i;
                }, timeoutOperation: _read)
                .then(done.add),
          );
        }
        async.elapse(const Duration(seconds: 5));
        expect(done, List.generate(50, (i) => i));
      });
    });

    test('the next native call starts only after the previous one completed', () {
      timed((async) {
        unawaited(
          q.run<int>('a', call('a', 1, after: const Duration(seconds: 1)), timeoutOperation: _read),
        );
        unawaited(q.run<int>('b', call('b', 2), timeoutOperation: _read));
        async.flushMicrotasks();
        expect(log, ['start a']);
        async.elapse(const Duration(seconds: 1));
        expect(log, ['start a', 'end a', 'start b', 'end b']);
      });
    });
  });

  group('timeouts (B-Q-2)', () {
    test('a timeout fails the op with BleTimeout, ends the queue and reports it once', () {
      timed((async) {
        final a = _Outcome(q.run('readCharacteristic', never<int>('a'), timeoutOperation: _read));
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(milliseconds: 9999));
        expect(a.done, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(
          a.error,
          isA<BleTimeout>()
              .having((e) => e.operation, 'operation', _read)
              .having((e) => e.after, 'after', const Duration(seconds: 10)),
        );
        expect(fatal, [same(a.error)]);
        expect(log, ['start a'], reason: 'the next op is not sent after a fatal timeout');
        expect(b.done, isFalse, reason: 'it waits for the session to end the queue');
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(b.error, isA<BleDisconnected>());
        expect(log, ['start a']);
      });
    });

    test('a per-call timeout overrides operationTimeout: shorter fires', () {
      timed((async) {
        final a = _Outcome(
          q.run('a', never<int>('a'), timeoutOperation: _read, timeout: const Duration(seconds: 1)),
        );
        async.elapse(const Duration(seconds: 1));
        expect(
          a.error,
          isA<BleTimeout>().having((e) => e.after, 'after', const Duration(seconds: 1)),
        );
        q.end(const BleDisconnected(id: _id));
      });
    });

    test('a per-call timeout overrides operationTimeout: longer lets a late reply through', () {
      timed((async) {
        final a = _Outcome(
          q.run(
            'a',
            call('a', 7, after: const Duration(seconds: 15)),
            timeoutOperation: _read,
            timeout: const Duration(seconds: 20),
          ),
        );
        async.elapse(const Duration(seconds: 15));
        expect(a.value, 7);
        expect(fatal, isEmpty);
      });
    });

    test('a zero or negative per-call timeout is a BleInvalidArgument, nothing is sent', () {
      timed((async) {
        for (final t in [Duration.zero, const Duration(seconds: -1)]) {
          final a = _Outcome(q.run('a', call('a', 1), timeoutOperation: _read, timeout: t));
          async.flushMicrotasks();
          expect(a.error, isA<BleInvalidArgument>());
        }
        expect(log, isEmpty);
      });
    });

    // Bridge contract: one GATT call at a time per device. A timed-out requestMtu may still be
    // pending natively, so the next call waits until native settled it.
    test('a non-fatal timeout (requestMtu) fails the call at once; the next waits for native', () {
      timed((async) {
        final mtu = Completer<int>();
        final a = _Outcome(
          q.run(
            'requestMtu',
            () {
              log.add('start mtu');
              return mtu.future;
            },
            timeoutOperation: BleTimeoutOperation.mtu,
            fatalTimeout: false,
          ),
        );
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 10));
        expect(
          a.error,
          isA<BleTimeout>().having((e) => e.operation, 'op', BleTimeoutOperation.mtu),
        );
        expect(log, ['start mtu'], reason: 'the MTU request is still pending natively');
        expect(b.done, isFalse);
        mtu.complete(247); // the late reply settles it; its value is ignored
        async.elapse(Duration.zero);
        expect(b.value, 2);
        expect(log, ['start mtu', 'start b', 'end b']);
        expect(a.error, isA<BleTimeout>());
        expect(fatal, isEmpty);
      });
    });

    // B-Q-2: whoever noticed the timeout, the late reply may still arrive on the link, so a native
    // timeout of a fatal-timeout operation is fatal too. `after` is zero: native's bound is unknown.
    test('a native timeout error on a fatal-timeout op is fatal too (B-Q-2)', () {
      timed((async) {
        final a = _Outcome(
          q.run<int>(
            'a',
            () => Future.error(_error(PlatformErrorCode.timeout)),
            timeoutOperation: _read,
          ),
        );
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(Duration.zero);
        expect(
          a.error,
          isA<BleTimeout>()
              .having((e) => e.operation, 'op', _read)
              .having((e) => e.after, 'after (unknown)', Duration.zero),
        );
        expect(fatal, [same(a.error)]);
        expect(log, isEmpty, reason: 'b is not sent');
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(b.error, isA<BleDisconnected>());
      });
    });

    test('a native timeout error on a non-fatal op fails only that call', () {
      timed((async) {
        final a = _Outcome(
          q.run<int>(
            'requestMtu',
            () => Future.error(_error(PlatformErrorCode.timeout)),
            timeoutOperation: BleTimeoutOperation.mtu,
            fatalTimeout: false,
          ),
        );
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(Duration.zero);
        expect(a.error, isA<BleTimeout>());
        expect(b.value, 2, reason: 'native answered: nothing is pending');
        expect(fatal, isEmpty);
      });
    });

    test('the timeout starts when the op runs, not when it is queued', () {
      timed((async) {
        unawaited(
          q.run<int>('a', call('a', 1, after: const Duration(seconds: 8)), timeoutOperation: _read),
        );
        final b = _Outcome(
          q.run('b', call('b', 2, after: const Duration(seconds: 8)), timeoutOperation: _read),
        );
        async.elapse(const Duration(seconds: 16));
        expect(b.value, 2);
        expect(fatal, isEmpty);
      });
    });
  });

  group('failure isolation (B-Q-3, B-ER-1)', () {
    test('a failed op does not block the next; the error is mapped with nativeCode', () {
      timed((async) {
        final a = _Outcome(
          q.run<int>(
            'readCharacteristic',
            () => Future.error(_error(PlatformErrorCode.gattError, nativeCode: 0x81)),
            timeoutOperation: _read,
          ),
        );
        final b = _Outcome(
          q.run<int>('b', () => throw StateError('sync throw'), timeoutOperation: _read),
        );
        final c = _Outcome(q.run('c', call('c', 3), timeoutOperation: _read));
        async.elapse(Duration.zero);
        expect(a.error, isA<BleException>().having((e) => e.nativeCode, 'nativeCode', 0x81));
        expect(b.error, isA<BleException>(), reason: 'no native exception leaks');
        expect(c.value, 3);
      });
    });
  });

  group('end (B-Q-4, B-CN-6/7)', () {
    test('ending fails the running and every queued op with the error, in order', () {
      timed((async) {
        final order = <String>[];
        for (final n in ['a', 'b', 'c']) {
          unawaited(
            q
                .run(n, never<int>(n), timeoutOperation: _read)
                .then(
                  (_) {},
                  onError: (Object e) {
                    expect(e, isA<BleDisconnected>());
                    order.add(n);
                  },
                ),
          );
        }
        async.flushMicrotasks();
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(order, ['a', 'b', 'c']);
        expect(log, ['start a']);
        expect(fatal, isEmpty);
      });
    });

    test('an op added after the end fails at once without a native call', () {
      timed((async) {
        q.end(const BleDisconnected(id: _id));
        final a = _Outcome(q.run('a', call('a', 1), timeoutOperation: _read));
        async.flushMicrotasks();
        expect(a.error, isA<BleDisconnected>());
        expect(log, isEmpty);
      });
    });

    test('a late reply of an ended op is ignored', () {
      timed((async) {
        final gate = Completer<int>();
        final a = _Outcome(q.run('a', () => gate.future, timeoutOperation: _read));
        async.flushMicrotasks();
        q.end(const BleDisconnected(id: _id));
        gate.complete(1);
        async.flushMicrotasks();
        expect(a.error, isA<BleDisconnected>());
      });
    });

    test('paused, queued ops wait; their timeouts start when they run', () {
      timed((async) {
        q.pause();
        final a = _Outcome(
          q.run('a', call('a', 1, after: const Duration(seconds: 9)), timeoutOperation: _read),
        );
        async.elapse(const Duration(seconds: 30));
        expect(a.done, isFalse);
        expect(log, isEmpty);
        q.resume();
        async.elapse(const Duration(seconds: 9));
        expect(a.value, 1);
      });
    });

    test('paused, then ended: queued ops fail without a native call', () {
      timed((async) {
        q.pause();
        final a = _Outcome(q.run('a', call('a', 1), timeoutOperation: _read));
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(a.error, isA<BleDisconnected>());
        expect(log, isEmpty);
      });
    });
  });

  group('busy retry (B-Q-5)', () {
    Future<int> Function() busy(int times, List<Duration> at, FakeAsync async) {
      var n = 0;
      return () {
        at.add(async.elapsed);
        if (n++ < times) return Future.error(_error(PlatformErrorCode.busy, nativeCode: 201));
        return Future.value(42);
      };
    }

    test('busy is retried after 10, 50 and 200 ms, then BleBusy', () {
      timed((async) {
        final at = <Duration>[];
        final a = _Outcome(
          q.run('writeCharacteristic', busy(4, at, async), timeoutOperation: _read),
        );
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 1));
        expect(at, const [
          Duration.zero,
          Duration(milliseconds: 10),
          Duration(milliseconds: 60),
          Duration(milliseconds: 260),
        ]);
        expect(a.error, isA<BleBusy>().having((e) => e.nativeCode, 'nativeCode', 201));
        expect(b.value, 2, reason: 'the queue goes on');
      });
    });

    test('a retry that succeeds completes the op', () {
      timed((async) {
        final at = <Duration>[];
        final a = _Outcome(q.run('w', busy(2, at, async), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 1));
        expect(a.value, 42);
        expect(at, hasLength(3));
      });
    });

    test('ending during a retry wait fails the op and leaves no timer', () {
      timed((async) {
        final at = <Duration>[];
        final a = _Outcome(q.run('w', busy(4, at, async), timeoutOperation: _read));
        async.elapse(const Duration(milliseconds: 5));
        q.end(const BleDisconnected(id: _id));
        async.elapse(const Duration(seconds: 1));
        expect(a.error, isA<BleDisconnected>());
        expect(at, hasLength(1));
      });
    });
  });

  group('hold (B-Q-6)', () {
    test('ops after a holding op wait for its whole body; steps run inside it', () {
      timed((async) {
        final h = _Outcome(
          q.hold((steps) async {
            final x = await steps.run(
              's1',
              call('s1', 1, after: const Duration(seconds: 6)),
              timeoutOperation: _read,
            );
            final y = await steps.run(
              's2',
              call('s2', 2, after: const Duration(seconds: 6)),
              timeoutOperation: _read,
            );
            return x + y;
          }),
        );
        final b = _Outcome(q.run('b', call('b', 3), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 12));
        expect(h.value, 3, reason: 'the timeout applies per step, not to the whole');
        expect(b.value, 3);
        expect(log, ['start s1', 'end s1', 'start s2', 'end s2', 'start b', 'end b']);
      });
    });

    test('a step timeout reaches the body; the end is reported after the body', () {
      timed((async) {
        final h = _Outcome(
          q.hold((steps) async {
            try {
              await steps.run('s1', never<int>('s1'), timeoutOperation: _read);
            } on BleTimeout {
              expect(fatal, isEmpty, reason: 'reported when the holding op ends');
              // A later step after a fatal timeout is not sent.
              await expectLater(
                steps.run('s2', call('s2', 2), timeoutOperation: _read),
                throwsA(isA<BleDisconnected>()),
              );
              rethrow;
            }
            return 0;
          }),
        );
        async.elapse(const Duration(seconds: 10));
        expect(h.error, isA<BleTimeout>());
        expect(fatal, hasLength(1));
        expect(log, ['start s1']);
        q.end(const BleDisconnected(id: _id));
      });
    });

    test('ending while holding fails the holding op; its later steps fail at once', () {
      timed((async) {
        final stepErrors = <Object>[];
        final h = _Outcome(
          q.hold((steps) async {
            for (final n in ['s1', 's2']) {
              try {
                await steps.run(n, never<int>(n), timeoutOperation: _read);
              } catch (e) {
                stepErrors.add(e);
              }
            }
            return 0;
          }),
        );
        async.flushMicrotasks();
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(h.error, isA<BleDisconnected>());
        expect(stepErrors, [isA<BleDisconnected>(), isA<BleDisconnected>()]);
        expect(log, ['start s1'], reason: 's1 in flight is failed; s2 is never sent');
      });
    });
  });
}
