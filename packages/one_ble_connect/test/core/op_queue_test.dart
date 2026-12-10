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

  // Bridge contract: one GATT call at a time per device. After a non-fatal timeout the queue keeps
  // its slot until native settles the call, bounded by a hard cap (max(2 × timeout, 5 s) from send).
  group('a non-fatal timeout holds the slot until native settles it (B-Q-2)', () {
    Future<int> Function() pending(String name, Completer<int> c) => () {
      log.add('start $name');
      return c.future;
    };

    Future<int> mtu(Completer<int> c, {Duration? timeout}) => q.run(
      'requestMtu',
      pending('mtu', c),
      timeoutOperation: BleTimeoutOperation.mtu,
      timeout: timeout,
      fatalTimeout: false,
    );

    test('a late failure settles it too', () {
      timed((async) {
        final c = Completer<int>();
        final a = _Outcome(mtu(c));
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 12));
        expect(log, ['start mtu']);
        c.completeError(_error(PlatformErrorCode.gattError));
        async.elapse(Duration.zero);
        expect(a.error, isA<BleTimeout>(), reason: 'the caller keeps its timeout');
        expect(b.value, 2);
        expect(fatal, isEmpty);
      });
    });

    test('not settled after 2 × timeout from send: fatal, once; nothing more is sent', () {
      timed((async) {
        final c = Completer<int>();
        final a = _Outcome(mtu(c));
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 10));
        expect(a.error, isA<BleTimeout>());
        async.elapse(const Duration(milliseconds: 9999));
        expect(fatal, isEmpty);
        async.elapse(const Duration(milliseconds: 1));
        expect(fatal, [
          isA<BleTimeout>()
              .having((e) => e.operation, 'op', BleTimeoutOperation.mtu)
              .having((e) => e.after, 'after', const Duration(seconds: 20)),
        ]);
        async.elapse(const Duration(minutes: 1));
        expect(fatal, hasLength(1));
        expect(log, ['start mtu'], reason: 'b is never sent');
        expect(b.done, isFalse, reason: 'it waits for the session to end the queue');
        q.end(const BleDisconnected(id: _id));
        c.complete(247); // too late: ignored
        async.flushMicrotasks();
        expect(b.error, isA<BleDisconnected>());
        expect(log, ['start mtu']);
      });
    });

    test('the hard cap is at least 5 s', () {
      timed((async) {
        final c = Completer<int>();
        unawaited(mtu(c, timeout: const Duration(seconds: 1)).catchError((_) => 0));
        async.elapse(const Duration(milliseconds: 4999));
        expect(fatal, isEmpty);
        async.elapse(const Duration(milliseconds: 1));
        expect(fatal, hasLength(1));
        q.end(const BleDisconnected(id: _id));
      });
    });

    test('end() during the hold fails the queued ops at once and cancels the cap', () {
      timed((async) {
        final c = Completer<int>();
        final a = _Outcome(mtu(c));
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.elapse(const Duration(seconds: 11));
        expect(a.error, isA<BleTimeout>());
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(b.error, isA<BleDisconnected>());
        async.elapse(const Duration(minutes: 1));
        c.complete(247);
        async.flushMicrotasks();
        expect(fatal, isEmpty);
        expect(log, ['start mtu']);
      });
    });

    test('inside a hold the next step waits too', () {
      timed((async) {
        final c = Completer<int>();
        final h = _Outcome(
          q.hold((steps) async {
            try {
              await steps.run(
                'requestMtu',
                pending('mtu', c),
                timeoutOperation: BleTimeoutOperation.mtu,
                fatalTimeout: false,
              );
            } on BleTimeout {
              // not fatal
            }
            return steps.run('s2', call('s2', 2), timeoutOperation: _read);
          }),
        );
        async.elapse(const Duration(seconds: 15));
        expect(log, ['start mtu']);
        c.complete(247);
        async.elapse(Duration.zero);
        expect(h.value, 2);
        expect(log, ['start mtu', 'start s2', 'end s2']);
      });
    });

    test("the next op's timeout starts when it is sent, not while it waits", () {
      timed((async) {
        final c = Completer<int>();
        unawaited(mtu(c).catchError((_) => 0));
        final b = _Outcome(
          q.run('b', call('b', 2, after: const Duration(seconds: 9)), timeoutOperation: _read),
        );
        async.elapse(const Duration(seconds: 15));
        c.complete(247);
        async.elapse(const Duration(seconds: 9));
        expect(b.value, 2);
        expect(fatal, isEmpty);
      });
    });
  });

  group('one native call at a time', () {
    test('a body that stops waiting for its step keeps the slot until the step ends', () {
      timed((async) {
        final gate = Completer<int>();
        final h = _Outcome(
          q.hold<int>((steps) async {
            unawaited(
              steps
                  .run('s1', () {
                    log.add('start s1');
                    return gate.future;
                  }, timeoutOperation: _read)
                  .catchError((_) => 0),
            );
            throw const BleCancelled(message: 'gave up');
          }),
        );
        final b = _Outcome(q.run('b', call('b', 2), timeoutOperation: _read));
        async.flushMicrotasks();
        expect(h.error, isA<BleCancelled>());
        expect(log, ['start s1'], reason: 's1 is still pending natively');
        gate.complete(1);
        async.elapse(Duration.zero);
        expect(b.value, 2);
        expect(log, ['start s1', 'start b', 'end b']);
      });
    });

    test('ending while such a step is in flight cancels its timer', () {
      timed((async) {
        final h = _Outcome(
          q.hold<int>((steps) async {
            unawaited(
              steps.run('s1', never<int>('s1'), timeoutOperation: _read).catchError((_) => 0),
            );
            throw const BleCancelled(message: 'gave up');
          }),
        );
        async.flushMicrotasks();
        expect(h.error, isA<BleCancelled>());
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(fatal, isEmpty);
      });
    });
  });

  group('misuse', () {
    test('run or hold on the same queue inside a hold body is a BleInvalidState', () {
      timed((async) {
        final errors = <Object>[];
        final h = _Outcome(
          q.hold((steps) async {
            for (final f in <Future<int> Function()>[
              () => q.run('inner', call('inner', 1), timeoutOperation: _read),
              () => q.hold((_) async => 1),
            ]) {
              try {
                await f();
              } catch (e) {
                errors.add(e);
              }
            }
            return 0;
          }),
        );
        async.elapse(const Duration(seconds: 1));
        expect(h.value, 0, reason: 'no deadlock');
        expect(errors, [isA<BleInvalidState>(), isA<BleInvalidState>()]);
        expect(log, isEmpty);
      });
    });

    test('another queue inside a hold body works; work it schedules for later is queued', () {
      timed((async) {
        final other = OpQueue(
          deviceId: _id,
          timeout: const Duration(seconds: 1),
          onFatalTimeout: fatal.add,
        );
        late Future<int> later;
        final h = _Outcome(
          q.hold((steps) async {
            later = Future.delayed(
              const Duration(seconds: 1),
              () => q.run('later', call('later', 3), timeoutOperation: _read),
            );
            return other.run('o', call('o', 2), timeoutOperation: _read);
          }),
        );
        final l = _Outcome(Future.delayed(Duration.zero, () => later));
        async.elapse(const Duration(seconds: 2));
        expect(h.value, 2);
        expect(l.value, 3, reason: 'the hold ended before: not inside it any more');
      });
    });

    test('a step while another step is in flight is a StateError; steps run one after another', () {
      timed((async) {
        Object? error;
        final h = _Outcome(
          q.hold((steps) async {
            final first = steps.run(
              's1',
              call('s1', 1, after: const Duration(seconds: 1)),
              timeoutOperation: _read,
            );
            try {
              await steps.run('s2', call('s2', 2), timeoutOperation: _read);
            } catch (e) {
              error = e;
            }
            return first;
          }),
        );
        async.elapse(const Duration(seconds: 1));
        expect(error, isA<StateError>());
        expect(h.value, 1);
        expect(log, ['start s1', 'end s1']);
      });
    });

    test('a zero or negative step timeout is a BleInvalidArgument, nothing is sent', () {
      timed((async) {
        final errors = <Object>[];
        final h = _Outcome(
          q.hold((steps) async {
            for (final t in [Duration.zero, const Duration(seconds: -1)]) {
              try {
                await steps.run('s', call('s', 1), timeoutOperation: _read, timeout: t);
              } catch (e) {
                errors.add(e);
              }
            }
            return 0;
          }),
        );
        async.flushMicrotasks();
        expect(h.value, 0);
        expect(errors, [isA<BleInvalidArgument>(), isA<BleInvalidArgument>()]);
        expect(log, isEmpty);
      });
    });

    test('after the end an invalid timeout fails with the end error', () {
      timed((async) {
        q.end(const BleDisconnected(id: _id));
        final a = _Outcome(
          q.run('a', call('a', 1), timeoutOperation: _read, timeout: Duration.zero),
        );
        async.flushMicrotasks();
        expect(a.error, isA<BleDisconnected>());
      });
    });
  });

  group('stop (disconnecting)', () {
    test('a running hold body cannot send more steps: BleDisconnected, no native call', () {
      timed((async) {
        final gate = Completer<void>();
        final h = _Outcome(
          q.hold((steps) async {
            await steps.run('s1', call('s1', 1), timeoutOperation: _read);
            await gate.future;
            return steps.run('s2', call('s2', 2), timeoutOperation: _read);
          }),
        );
        final b = _Outcome(q.run('b', call('b', 3), timeoutOperation: _read));
        async.elapse(Duration.zero);
        q.stop();
        gate.complete();
        async.flushMicrotasks();
        expect(h.error, isA<BleDisconnected>());
        expect(b.done, isFalse, reason: 'queued ops wait for the end');
        expect(log, ['start s1', 'end s1']);
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(b.error, isA<BleDisconnected>());
        expect(fatal, isEmpty);
      });
    });
  });

  group('timeouts, more', () {
    test('each busy retry attempt gets a fresh timeout', () {
      timed((async) {
        var n = 0;
        final a = _Outcome(
          q.run<int>(
            'w',
            () => Future.delayed(const Duration(milliseconds: 900), () {
              if (n++ < 2) throw _error(PlatformErrorCode.busy);
              return 42;
            }),
            timeoutOperation: _read,
            timeout: const Duration(seconds: 1),
          ),
        );
        async.elapse(const Duration(seconds: 5));
        expect(a.value, 42, reason: '3 × 900 ms + retries is over 1 s, each attempt is not');
        expect(fatal, isEmpty);
      });
    });

    test('onFatalTimeout is called once across several timed-out steps', () {
      timed((async) {
        final c = Completer<int>();
        final h = _Outcome(
          q.hold((steps) async {
            for (final n in ['s1', 's2']) {
              try {
                await steps.run(
                  n,
                  n == 's1'
                      ? () {
                          log.add('start s1');
                          return c.future;
                        }
                      : never<int>(n),
                  timeoutOperation: _read,
                  fatalTimeout: n == 's2',
                );
              } on BleException {
                // go on
              }
            }
            return 0;
          }),
        );
        // s1 times out (not fatal) at 10 s and is capped at 20 s (fatal); s2 is never sent.
        async.elapse(const Duration(minutes: 1));
        expect(fatal, hasLength(1));
        q.end(const BleDisconnected(id: _id));
        async.flushMicrotasks();
        expect(h.error, isA<BleDisconnected>());
        expect(fatal, hasLength(1));
        expect(log, ['start s1']);
      });
    });

    test('a fatal step timeout, then a step that fails at once: reported once', () {
      timed((async) {
        final h = _Outcome(
          q.hold((steps) async {
            for (final n in ['s1', 's2']) {
              try {
                await steps.run(n, never<int>(n), timeoutOperation: _read);
              } on BleException {
                // go on
              }
            }
            return 0;
          }),
        );
        async.elapse(const Duration(minutes: 1));
        expect(h.value, 0);
        expect(fatal, hasLength(1));
        expect(log, ['start s1']);
        q.end(const BleDisconnected(id: _id));
      });
    });
  });
}
