// Core connect / BleSession checks not covered by the conformance scenarios (T-206a): sharing one
// attempt (B-CN-1), timers and their cleanup (B-CN-3), ordering and cancel races (B-CN-4), late
// native events of an ended attempt, link drops during MTU / discovery, the power-off teardown
// (B-AD-3, session part), independence of sessions (B-CN-10) and resetCore.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/session.dart'
    show discoveredServices, negotiatedMtu, sessionQueue;
import 'package:one_ble_connect/src/testing_hooks.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// A scripted bridge for connections. Its controllers live as long as the test.
// ignore_for_file: close_sinks
final class _Platform extends BlePlatform {
  PlatformAdapterState state = PlatformAdapterState.poweredOn;
  final List<String> calls = [];
  final StreamController<PlatformAdapterState> states = StreamController.broadcast();
  final StreamController<PlatformConnectionEvent> events = StreamController.broadcast();

  /// Pending native connects; completed by the test, or at once when [autoLink] is true.
  final Map<String, Completer<void>> connects = {};
  bool autoLink = true;

  /// Thrown by the next connect / requestMtu / discoverServices / disconnect.
  Object? connectError;
  Object? mtuError;
  Object? discoverError;
  Object? disconnectError;

  /// When set, requestMtu / discoverServices complete only when the test completes these.
  Completer<int>? mtuGate;
  Completer<List<PlatformService>>? discoverGate;
  Completer<void>? disconnectGate;

  @override
  Future<void> initialize() async => calls.add('initialize');

  @override
  Future<PlatformAdapterState> getAdapterState() async => state;

  @override
  Future<PlatformPermissionStatus> checkPermissions(List<PlatformRole> r, bool l) async =>
      PlatformPermissionStatus(overall: PlatformReadiness.ready, details: {});

  @override
  Future<PlatformPermissionStatus> requestPermissions(List<PlatformRole> r, bool l) async =>
      PlatformPermissionStatus(overall: PlatformReadiness.ready, details: {});

  @override
  Future<void> setNativeLogLevel(int level) async {}

  @override
  Future<void> connect(String deviceId, PlatformConnectOptions options) {
    calls.add('connect($deviceId)');
    if (connectError case final e?) {
      connectError = null;
      return Future.error(e);
    }
    final c = connects[deviceId] = Completer<void>();
    if (autoLink) c.complete();
    return c.future;
  }

  @override
  Future<void> disconnect(String deviceId) async {
    calls.add('disconnect($deviceId)');
    await disconnectGate?.future;
    if (disconnectError case final e?) {
      disconnectError = null;
      throw e;
    }
    if (connects.remove(deviceId) case final c? when !c.isCompleted) {
      c.completeError(_error(PlatformErrorCode.cancelled));
    }
    drop(deviceId);
  }

  @override
  Future<int> requestMtu(String deviceId, int desired) async {
    calls.add('requestMtu($deviceId, $desired)');
    if (mtuError case final e?) {
      mtuError = null;
      throw e;
    }
    return mtuGate?.future ?? Future.value(247);
  }

  @override
  Future<List<PlatformService>> discoverServices(String deviceId) async {
    calls.add('discoverServices($deviceId)');
    if (discoverError case final e?) {
      discoverError = null;
      throw e;
    }
    return discoverGate?.future ?? Future.value(const <PlatformService>[]);
  }

  @override
  Stream<PlatformAdapterState> get adapterStates => states.stream;

  @override
  Stream<PlatformConnectionEvent> get connectionEvents => events.stream;

  @override
  Stream<PlatformLogRecord> get nativeLogs => const Stream.empty();

  void emit(PlatformAdapterState s) {
    state = s;
    states.add(s);
  }

  /// A `disconnected` connection event, as native sends after a drop, failure or cancel.
  void drop(String id, {int? code}) => events.add(
    PlatformConnectionEvent(
      deviceId: id,
      state: PlatformConnectionState.disconnected,
      error: code == null
          ? null
          : PlatformErrorDetails(
              code: PlatformErrorCode.disconnected,
              nativeCode: code,
              nativeDomain: 'gattStack',
            ),
    ),
  );

  int count(String call) => calls.where((c) => c == call).length;
}

PlatformException _error(PlatformErrorCode code, {int? nativeCode}) => PlatformException(
  code: code.name,
  message: code.name,
  details: PlatformErrorDetails(code: code, nativeCode: nativeCode, nativeDomain: 'gatt'),
);

const DeviceId _a = DeviceId('AA:AA:AA:AA:AA:AA');
const DeviceId _b = DeviceId('BB:BB:BB:BB:BB:BB');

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
  late _Platform platform;
  final central = BleCentral.instance;

  setUp(() {
    resetCore();
    platform = _Platform();
    BlePlatform.instance = platform;
  });
  tearDown(resetCore);

  /// Runs [body] on fake time and checks no timer is left behind.
  void timed(void Function(FakeAsync async) body) => fakeAsync((async) {
    body(async);
    async.flushMicrotasks();
    expect(async.pendingTimers, isEmpty, reason: 'no timer left');
  });

  group('one session per device (B-CN-1)', () {
    test('concurrent connects share one native attempt; the first options win', () {
      timed((async) {
        platform.autoLink = false;
        final logs = <BleLogRecord>[];
        BleAdapter.instance.logLevel = BleLogLevel.info;
        final sub = BleAdapter.instance.logs.listen(logs.add);
        final first = _Outcome(central.connect(_a, options: const ConnectOptions(discover: false)));
        async.flushMicrotasks();
        final second = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(platform.count('connect(${_a.value})'), 1);
        platform.connects[_a.value]!.complete();
        async.flushMicrotasks();
        expect(first.value, isNotNull);
        expect(second.value, same(first.value));
        expect(platform.count('discoverServices(${_a.value})'), 0, reason: 'first options');
        expect(
          logs.where((r) => r.deviceId == _a && r.message.contains('ignored')),
          hasLength(1),
          reason: 'later options are logged as ignored',
        );
        unawaited(sub.cancel());
        unawaited(first.value!.disconnect());
      });
    });

    test('connect with an open session returns it without a native call', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.calls.clear();
        final again = _Outcome(
          central.connect(_a, options: const ConnectOptions(requestMtu: false)),
        );
        async.flushMicrotasks();
        expect(again.value, same(s.value));
        expect(platform.calls, isEmpty);
        unawaited(s.value!.disconnect());
      });
    });

    test('connect while the session disconnects waits for closed, then a new session', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final session = s.value!;
        final gate = platform.disconnectGate = Completer<void>();
        unawaited(session.disconnect());
        async.flushMicrotasks();
        expect(session.state, SessionState.disconnecting);
        final next = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(next.done, isFalse, reason: 'waits for closed');
        platform.disconnectGate = null;
        gate.complete();
        async.flushMicrotasks();
        expect(session.state, SessionState.closed);
        expect(next.value, isNot(same(session)));
        expect(next.value!.state, SessionState.connected);
        unawaited(next.value!.disconnect());
      });
    });

    // S1 (PR #24 review): an attempt whose abort already landed is ending; connect must not join it.
    for (final teardown in ['cancelConnect', 'disconnect', 'timeout', 'power-off']) {
      test('connect right after an unawaited $teardown starts a new attempt', () {
        timed((async) {
          platform.autoLink = false;
          final gate = platform.disconnectGate = Completer<void>();
          final first = _Outcome(
            central.connect(_a, options: const ConnectOptions(timeout: Duration(seconds: 5))),
          );
          async.flushMicrotasks();
          final firstSession = central.sessions.single;
          switch (teardown) {
            case 'cancelConnect':
              unawaited(central.cancelConnect(_a));
            case 'disconnect':
              unawaited(firstSession.disconnect());
            case 'timeout':
              async.elapse(const Duration(seconds: 5));
            case 'power-off':
              platform.emit(PlatformAdapterState.poweredOff);
              async.flushMicrotasks(); // the event reaches the core; close waits for the gate
          }
          expect(first.done, isFalse, reason: 'aborted, not yet closed');
          final next = _Outcome(central.connect(_a));
          async.flushMicrotasks();
          expect(next.done, isFalse, reason: 'waits for the ending attempt to close');
          if (teardown == 'power-off') {
            platform.emit(PlatformAdapterState.poweredOn);
            async.flushMicrotasks();
            expect(next.done, isFalse, reason: 'still waits for the ending attempt');
          }
          platform.disconnectGate = null;
          gate.complete();
          async.flushMicrotasks();
          expect(first.error, isA<BleException>());
          expect(firstSession.state, SessionState.closed);
          expect(platform.count('connect(${_a.value})'), 2, reason: 'a new native attempt');
          platform.connects[_a.value]!.complete();
          async.flushMicrotasks();
          expect(next.value, isNot(same(firstSession)));
          expect(next.value!.state, SessionState.connected);
          unawaited(next.value!.disconnect());
        });
      });
    }

    // N2 (PR #24 review): later options are ignored (B-CN-1), so they are not validated either.
    test('options of a connect to an open session are not validated', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final again = _Outcome(
          central.connect(_a, options: const ConnectOptions(timeout: Duration.zero)),
        );
        async.flushMicrotasks();
        expect(again.error, isNull);
        expect(again.value, same(s.value));
        unawaited(s.value!.disconnect());
      });
    });

    test('sessions lists open sessions, a copy, and drops closed ones', () {
      timed((async) {
        platform.autoLink = false;
        final pending = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final list = central.sessions;
        expect(list.map((s) => s.deviceId), [_a]);
        expect(list.single.state, SessionState.connecting);
        platform.connects[_a.value]!.complete();
        async.flushMicrotasks();
        expect(central.sessions.single, same(pending.value));
        unawaited(pending.value!.disconnect());
        async.flushMicrotasks();
        expect(central.sessions, isEmpty);
        expect(list, hasLength(1), reason: 'a copy');
      });
    });
  });

  group('initial attempt (B-CN-2, B-CN-3)', () {
    test('completes after link, MTU request (517) and discovery, in that order', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(platform.calls.where((c) => c.contains(_a.value)), [
          'connect(${_a.value})',
          'requestMtu(${_a.value}, 517)',
          'discoverServices(${_a.value})',
        ]);
        expect(s.value!.state, SessionState.connected);
        expect(negotiatedMtu(s.value!), 247, reason: 'the reply of the MTU request');
        expect(discoveredServices(s.value!), isEmpty, reason: 'the discovery result');
        unawaited(s.value!.disconnect());
      });
    });

    test('times out exactly at ConnectOptions.timeout, cancels natively, leaves no timer', () {
      timed((async) {
        platform.autoLink = false;
        final s = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(
              timeout: Duration(seconds: 3),
              reconnect: ReconnectPolicy.backoff(),
            ),
          ),
        );
        async.elapse(const Duration(milliseconds: 2999));
        expect(s.done, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(
          s.error,
          isA<BleTimeout>()
              .having((e) => e.operation, 'operation', BleTimeoutOperation.connect)
              .having((e) => e.after, 'after', const Duration(seconds: 3)),
        );
        expect(platform.count('disconnect(${_a.value})'), 1, reason: 'native attempt cancelled');
        expect(central.sessions, isEmpty);
      });
    });

    test('the timeout also covers the wait for an unknown radio', () {
      timed((async) {
        platform.state = PlatformAdapterState.unknown;
        final s = _Outcome(
          central.connect(_a, options: const ConnectOptions(timeout: Duration(seconds: 1))),
        );
        async.elapse(const Duration(seconds: 1));
        expect(s.error, isA<BleTimeout>());
        expect(platform.count('connect(${_a.value})'), 0);
        async.elapse(const Duration(seconds: 2));
      });
    });

    test('a native connect failure maps to BleConnectionFailed with id and nativeCode', () {
      timed((async) {
        platform.connectError = _error(PlatformErrorCode.connectionFailed, nativeCode: 133);
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(
          s.error,
          isA<BleConnectionFailed>()
              .having((e) => e.id, 'id', _a)
              .having((e) => e.nativeCode, 'nativeCode', 133),
        );
        expect(central.sessions, isEmpty);
      });
    });

    test('a link drop during the MTU request fails with BleConnectionFailed(nativeCode)', () {
      timed((async) {
        platform.mtuGate = Completer<int>();
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final states = <SessionState>[];
        central.sessions.single.states.listen(states.add);
        platform.drop(_a.value, code: 0x13);
        async.flushMicrotasks();
        expect(s.error, isA<BleConnectionFailed>().having((e) => e.nativeCode, 'code', 0x13));
        expect(platform.count('discoverServices(${_a.value})'), 0);
        expect(states, [SessionState.connecting, SessionState.closed]);
        platform.mtuGate!.complete(23); // a late reply is ignored
      });
    });

    test(
      'a link drop during discovery fails with BleConnectionFailed, not the discovery error',
      () {
        timed((async) {
          platform.discoverError = _error(PlatformErrorCode.disconnected);
          final s = _Outcome(central.connect(_a));
          async.flushMicrotasks();
          expect(s.done, isFalse, reason: 'waits for the disconnected event and its status');
          platform.drop(_a.value, code: 0x08);
          async.flushMicrotasks();
          expect(s.error, isA<BleConnectionFailed>().having((e) => e.nativeCode, 'code', 0x08));
        });
      },
    );

    test('a failed reply without its disconnected event fails after 500 ms', () {
      timed((async) {
        platform.discoverError = _error(PlatformErrorCode.disconnected, nativeCode: 0x16);
        final s = _Outcome(central.connect(_a));
        async.elapse(const Duration(milliseconds: 499));
        expect(s.done, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(s.error, isA<BleConnectionFailed>().having((e) => e.nativeCode, 'code', 0x16));
      });
    });

    // N1 (PR #24 review): once a reply failed with `disconnected`, the operation timer no longer
    // runs; the drop ends as BleConnectionFailed even in the last 500 ms of operationTimeout.
    test('a drop shortly before operationTimeout ends as BleConnectionFailed, not BleTimeout', () {
      timed((async) {
        platform.discoverGate = Completer<List<PlatformService>>();
        final s = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(operationTimeout: Duration(seconds: 2)),
          ),
        );
        async.elapse(const Duration(milliseconds: 1800));
        platform.discoverGate!.completeError(_error(PlatformErrorCode.disconnected));
        async.elapse(const Duration(milliseconds: 300));
        expect(s.done, isFalse, reason: 'still waiting for the disconnected event');
        platform.drop(_a.value, code: 0x08);
        async.flushMicrotasks();
        expect(s.error, isA<BleConnectionFailed>().having((e) => e.nativeCode, 'code', 0x08));
      });
    });

    test('an MTU failure is logged with deviceId and error, and connect goes on', () {
      timed((async) {
        final logs = <BleLogRecord>[];
        final sub = BleAdapter.instance.logs.listen(logs.add);
        platform.mtuError = _error(PlatformErrorCode.gattError, nativeCode: 6);
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(s.value!.state, SessionState.connected);
        expect(platform.count('discoverServices(${_a.value})'), 1);
        expect(
          logs.where((r) => r.level == BleLogLevel.warning && r.deviceId == _a && r.error != null),
          isNotEmpty,
        );
        unawaited(sub.cancel());
        unawaited(s.value!.disconnect());
      });
    });

    // B-Q-2 exception, D-23: an MTU timeout inside connect is logged, not fatal; the MTU stays 23.
    // Bridge contract: one GATT call at a time per device, so discovery waits until native settled
    // the timed-out MTU request.
    test(
      'an MTU request over operationTimeout is logged; discovery waits for native to settle it',
      () {
        timed((async) {
          final logs = <BleLogRecord>[];
          final sub = BleAdapter.instance.logs.listen(logs.add);
          platform.mtuGate = Completer<int>();
          final s = _Outcome(
            central.connect(
              _a,
              options: const ConnectOptions(operationTimeout: Duration(seconds: 2)),
            ),
          );
          async.elapse(const Duration(seconds: 2));
          expect(s.done, isFalse);
          expect(
            logs.where(
              (r) =>
                  r.level == BleLogLevel.warning &&
                  r.deviceId == _a &&
                  r.error is BleTimeout &&
                  (r.error! as BleTimeout).operation == BleTimeoutOperation.mtu,
            ),
            hasLength(1),
          );
          expect(
            platform.count('discoverServices(${_a.value})'),
            0,
            reason: 'the MTU request is still pending natively',
          );
          async.elapse(const Duration(seconds: 1));
          platform.mtuGate!.complete(247); // the late reply settles it; its value is ignored
          async.flushMicrotasks();
          expect(platform.count('discoverServices(${_a.value})'), 1);
          expect(s.value?.state, SessionState.connected);
          expect(platform.count('disconnect(${_a.value})'), 0, reason: 'the link stays up');
          expect(negotiatedMtu(s.value!), 23);
          unawaited(sub.cancel());
          unawaited(s.value!.disconnect());
        });
      },
    );

    test('a discovery over operationTimeout fails with BleTimeout(discover), link closed', () {
      timed((async) {
        platform.discoverGate = Completer<List<PlatformService>>();
        final s = _Outcome(central.connect(_a));
        async.elapse(const Duration(seconds: 10));
        expect(
          s.error,
          isA<BleTimeout>().having((e) => e.operation, 'op', BleTimeoutOperation.discover),
        );
        expect(platform.count('disconnect(${_a.value})'), 1);
      });
    });

    test('a discovery failure is thrown, the link closed, and a failure record logged', () {
      timed((async) {
        final logs = <BleLogRecord>[];
        final sub = BleAdapter.instance.logs.listen(logs.add);
        platform.discoverError = _error(PlatformErrorCode.gattError, nativeCode: 0x81);
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(s.error, isA<BleGattError>());
        expect(platform.count('disconnect(${_a.value})'), 1);
        expect(logs.where((r) => r.deviceId == _a && r.error is BleGattError), isNotEmpty);
        unawaited(sub.cancel());
      });
    });

    test('requestMtu: false and discover: false skip those native calls', () {
      timed((async) {
        final s = _Outcome(
          central.connect(_a, options: const ConnectOptions(requestMtu: false, discover: false)),
        );
        async.flushMicrotasks();
        expect(s.value!.state, SessionState.connected);
        expect(platform.calls.where((c) => c.contains(_a.value)), ['connect(${_a.value})']);
        expect(negotiatedMtu(s.value!), 23);
        expect(discoveredServices(s.value!), isNull);
        unawaited(s.value!.disconnect());
      });
    });

    test('a radio that is off fails before any native connect, no session', () {
      timed((async) {
        platform.state = PlatformAdapterState.poweredOff;
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(s.error, isA<BlePoweredOff>());
        expect(platform.count('connect(${_a.value})'), 0);
        expect(central.sessions, isEmpty);
      });
    });

    test('a zero or negative timeout is a BleInvalidArgument before any native call', () {
      timed((async) {
        final a = _Outcome(
          central.connect(_a, options: const ConnectOptions(timeout: Duration.zero)),
        );
        final b = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(operationTimeout: Duration(seconds: -1)),
          ),
        );
        async.flushMicrotasks();
        expect(a.error, isA<BleInvalidArgument>());
        expect(b.error, isA<BleInvalidArgument>());
        expect(platform.calls.where((c) => c.contains(_a.value)), isEmpty);
        expect(central.sessions, isEmpty);
      });
    });
  });

  group('cancelConnect (B-CN-4)', () {
    test('cancels the native attempt once; the late native result does not leak', () {
      timed((async) {
        platform.autoLink = false;
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final cancelled = _Outcome(central.cancelConnect(_a));
        async.flushMicrotasks();
        expect(s.error, isA<BleCancelled>());
        expect(cancelled.done, isTrue);
        expect(platform.count('disconnect(${_a.value})'), 1);
        expect(central.sessions, isEmpty);
      });
    });

    test('a cancel while waiting for the radio makes no native connect', () {
      timed((async) {
        platform.state = PlatformAdapterState.unknown;
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        unawaited(central.cancelConnect(_a));
        async.elapse(const Duration(seconds: 3));
        expect(s.error, isA<BleCancelled>());
        expect(platform.count('connect(${_a.value})'), 0);
      });
    });

    test('cancel during discovery fails connect with BleCancelled and closes the link', () {
      timed((async) {
        platform.discoverGate = Completer<List<PlatformService>>();
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        unawaited(central.cancelConnect(_a));
        async.flushMicrotasks();
        expect(s.error, isA<BleCancelled>());
        expect(platform.count('disconnect(${_a.value})'), 1);
        platform.discoverGate!.complete(const []);
      });
    });

    test('a connected session is not affected; nothing pending makes no native call', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.calls.clear();
        unawaited(central.cancelConnect(_a));
        unawaited(central.cancelConnect(_b));
        async.flushMicrotasks();
        expect(platform.calls, isEmpty);
        expect(s.value!.state, SessionState.connected);
        unawaited(s.value!.disconnect());
      });
    });

    // S2 (PR #24 review): an abort landing after the last step's reply but before `connected` must
    // not be lost; cancelConnect / disconnect always end (B-CN-8). The abort is sent k microtasks
    // after the last reply, for every k up to well past the point where connect has completed.
    for (final (name, options) in const [
      ('default options', ConnectOptions()),
      ('requestMtu: false, discover: false', ConnectOptions(requestMtu: false, discover: false)),
    ]) {
      for (final via in ['cancelConnect', 'disconnect']) {
        test('$via right after the last step always ends ($name)', () {
          for (var k = 0; k < 30; k++) {
            timed((async) {
              resetCore();
              platform = _Platform();
              BlePlatform.instance = platform;
              final gate = options.discover ? Completer<List<PlatformService>>() : null;
              platform
                ..discoverGate = gate
                ..autoLink = gate != null;
              final c = _Outcome(central.connect(_a, options: options));
              async.flushMicrotasks();
              final session = central.sessions.single;
              if (gate != null) {
                gate.complete(const []);
              } else {
                platform.connects[_a.value]!.complete();
              }
              late _Outcome<void> ended;
              void after(int n) => n == 0
                  ? ended = _Outcome(
                      via == 'disconnect' ? session.disconnect() : central.cancelConnect(_a),
                    )
                  : scheduleMicrotask(() => after(n - 1));
              after(k);
              async.flushMicrotasks();
              expect(ended.done, isTrue, reason: '$via completes (k=$k)');
              expect(c.done, isTrue, reason: 'connect completes (k=$k)');
              if (c.error != null) {
                expect(c.error, isA<BleCancelled>(), reason: 'k=$k');
                expect(session.state, SessionState.closed, reason: 'k=$k');
                expect(central.sessions, isEmpty, reason: 'k=$k');
              } else {
                // The abort came after `connected`: cancelConnect is a no-op, disconnect closes.
                expect(c.value, same(session));
                expect(
                  session.state,
                  via == 'disconnect' ? SessionState.closed : SessionState.connected,
                  reason: 'k=$k',
                );
                unawaited(session.disconnect());
              }
            });
          }
        });
      }
    }

    test('a late disconnected event of a cancelled attempt does not fail the next one', () {
      timed((async) {
        platform.autoLink = false;
        final first = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        unawaited(central.cancelConnect(_a));
        async.flushMicrotasks();
        expect(first.error, isA<BleCancelled>());
        final second = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.drop(_a.value, code: 0x16); // late event of the first attempt
        async.flushMicrotasks();
        platform.connects[_a.value]!.complete();
        async.flushMicrotasks();
        expect(second.value?.state, SessionState.connected);
        unawaited(second.value!.disconnect());
      });
    });
  });

  group('session lifecycle (B-CN-5, B-CN-8, B-CN-10)', () {
    test('states: current first to each listener; closed, then done', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final session = s.value!;
        final seen = <SessionState>[];
        var done = false;
        session.states.listen(seen.add, onDone: () => done = true);
        async.flushMicrotasks();
        expect(seen, [SessionState.connected]);
        unawaited(session.disconnect());
        async.flushMicrotasks();
        expect(seen, [SessionState.connected, SessionState.disconnecting, SessionState.closed]);
        expect(done, isTrue);
        final late = <SessionState>[];
        var lateDone = false;
        session.states.listen(late.add, onDone: () => lateDone = true);
        async.flushMicrotasks();
        expect(late, [SessionState.closed]);
        expect(lateDone, isTrue);
      });
    });

    test(
      'disconnect is idempotent: one native call, one closed; a native failure still closes',
      () {
        timed((async) {
          final s = _Outcome(central.connect(_a));
          async.flushMicrotasks();
          final session = s.value!;
          final seen = <SessionState>[];
          session.states.listen(seen.add);
          platform
            ..calls.clear()
            ..disconnectError = _error(PlatformErrorCode.unknown);
          final one = _Outcome(session.disconnect());
          final two = _Outcome(session.disconnect());
          async.flushMicrotasks();
          final three = _Outcome(session.disconnect());
          async.flushMicrotasks();
          expect([one.done, two.done, three.done], [true, true, true]);
          expect([one.error, two.error, three.error], [null, null, null]);
          expect(platform.count('disconnect(${_a.value})'), 1);
          expect(seen.where((s) => s == SessionState.closed), hasLength(1));
        });
      },
    );

    test('disconnect of a connecting session fails its connect with BleCancelled', () {
      timed((async) {
        platform.autoLink = false;
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final d = _Outcome(central.sessions.single.disconnect());
        async.flushMicrotasks();
        expect(s.error, isA<BleCancelled>());
        expect(d.done, isTrue);
        expect(central.sessions, isEmpty);
      });
    });

    test('a peer disconnect closes that session only (B-CN-10)', () {
      timed((async) {
        final a = _Outcome(central.connect(_a));
        final b = _Outcome(central.connect(_b));
        async.flushMicrotasks();
        platform.calls.clear();
        platform.drop(_a.value, code: 0x13);
        async.flushMicrotasks();
        expect(a.value!.state, SessionState.closed);
        expect(b.value!.state, SessionState.connected);
        expect(central.sessions, [b.value]);
        expect(platform.calls, isEmpty, reason: 'no native call for a peer drop');
        unawaited(b.value!.disconnect());
      });
    });

    test('a failed attempt on one device does not touch another session', () {
      timed((async) {
        final b = _Outcome(central.connect(_b));
        async.flushMicrotasks();
        platform.discoverError = _error(PlatformErrorCode.gattError, nativeCode: 0x81);
        final a = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        expect(a.error, isA<BleGattError>());
        expect(b.value!.state, SessionState.connected);
        unawaited(b.value!.disconnect());
      });
    });
  });

  group('power-off (B-AD-3, session part)', () {
    test('a none session goes to closed when the adapter leaves poweredOn', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final seen = <SessionState>[];
        var done = false;
        s.value!.states.listen(seen.add, onDone: () => done = true);
        async.flushMicrotasks();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(seen, [SessionState.connected, SessionState.closed]);
        expect(done, isTrue);
        expect(central.sessions, isEmpty);
      });
    });

    test('a pending connect fails with BlePoweredOff and cancels the native attempt', () {
      timed((async) {
        platform.autoLink = false;
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(s.error, isA<BlePoweredOff>());
        expect(platform.count('disconnect(${_a.value})'), 1);
      });
    });

    test('a closed session no longer reacts to power-off', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        unawaited(s.value!.disconnect());
        async.flushMicrotasks();
        final next = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(s.value!.state, SessionState.closed);
        expect(next.value!.state, SessionState.closed);
      });
    });
  });

  // T-207: the session's queue. Public GATT operations arrive with T-208b / T-212a; until then the
  // tests queue native calls through the internal seam `sessionQueue`.
  group('operation queue (B-Q-1, B-Q-2, B-Q-4, B-CN-6, B-CN-10)', () {
    const read = BleTimeoutOperation.read;

    /// A native call that never answers.
    Future<int> never() => Completer<int>().future;

    /// Records the outcome of each op in [order] when it completes.
    void track(List<String> order, String name, Future<int> f) => unawaited(
      f.then(
        (_) => order.add('$name ok'),
        onError: (Object e) => order.add('$name ${e.runtimeType}'),
      ),
    );

    test('the post-connect MTU request and discovery are the first queued operation, together', () {
      timed((async) {
        platform.mtuGate = Completer<int>();
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final queued = _Outcome(
          sessionQueue(central.sessions.single).run('probe', () async {
            platform.calls.add('probe');
            return 1;
          }, timeoutOperation: read),
        );
        async.flushMicrotasks();
        expect(platform.calls.contains('probe'), isFalse, reason: 'waits for the MTU request');
        platform.mtuGate!.complete(247);
        async.flushMicrotasks();
        expect(queued.value, 1);
        expect(s.value!.state, SessionState.connected);
        expect(
          platform.calls.where((c) => c != 'initialize'),
          [
            'connect(${_a.value})',
            'requestMtu(${_a.value}, 517)',
            'discoverServices(${_a.value})',
            'probe',
          ],
          reason:
              'MTU and discovery run as one held operation: an op queued while connecting runs after discovery',
        );
        unawaited(s.value!.disconnect());
      });
    });

    test('a GATT timeout fails the op, queued ops BleDisconnected in order, session closes', () {
      timed((async) {
        final s = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(operationTimeout: Duration(seconds: 3)),
          ),
        );
        async.flushMicrotasks();
        final session = s.value!;
        final states = <SessionState>[];
        session.states.listen(states.add);
        platform.calls.clear();
        final order = <String>[];
        final q = sessionQueue(session);
        track(order, 'a', q.run('readCharacteristic', never, timeoutOperation: read));
        for (final n in ['b', 'c']) {
          track(order, n, q.run(n, () async => 1, timeoutOperation: read));
        }
        async.elapse(const Duration(seconds: 3));
        expect(order, ['a BleTimeout', 'b BleDisconnected', 'c BleDisconnected']);
        expect(platform.calls, ['disconnect(${_a.value})'], reason: 'b and c never sent');
        expect(states, [SessionState.connected, SessionState.disconnecting, SessionState.closed]);
        expect(central.sessions, isEmpty);
        final after = _Outcome(q.run('d', () async => 1, timeoutOperation: read));
        async.flushMicrotasks();
        expect(after.error, isA<BleDisconnected>().having((e) => e.id, 'id', _a));
      });
    });

    test('a peer disconnect fails the running and queued ops with BleDisconnected, in order', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        final order = <String>[];
        final q = sessionQueue(s.value!);
        for (final n in ['a', 'b', 'c']) {
          track(order, n, q.run(n, never, timeoutOperation: read));
        }
        async.flushMicrotasks();
        platform.drop(_a.value, code: 0x13);
        async.flushMicrotasks();
        expect(order, ['a BleDisconnected', 'b BleDisconnected', 'c BleDisconnected']);
        expect(s.value!.state, SessionState.closed);
      });
    });

    test('disconnect() fails running and queued ops; ops while disconnecting are not sent', () {
      timed((async) {
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.disconnectGate = Completer<void>();
        final order = <String>[];
        final q = sessionQueue(s.value!);
        track(order, 'a', q.run('a', never, timeoutOperation: read));
        track(order, 'b', q.run('b', never, timeoutOperation: read));
        async.flushMicrotasks();
        unawaited(s.value!.disconnect());
        async.flushMicrotasks();
        platform.calls.clear();
        track(
          order,
          'c',
          q.run('c', () async {
            platform.calls.add('c');
            return 1;
          }, timeoutOperation: read),
        );
        async.flushMicrotasks();
        expect(order, isEmpty, reason: 'they fail when the session closes');
        platform.disconnectGate!.complete();
        async.flushMicrotasks();
        expect(order, ['a BleDisconnected', 'b BleDisconnected', 'c BleDisconnected']);
        expect(platform.calls, isEmpty, reason: 'c never sent');
      });
    });

    test('an MTU request native never settles: connect fails BleTimeout(mtu) at the cap', () {
      timed((async) {
        platform.mtuGate = Completer<int>();
        final s = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(operationTimeout: Duration(seconds: 2)),
          ),
        );
        // max(2 × 2 s, 5 s) from send.
        async.elapse(const Duration(milliseconds: 4999));
        expect(s.done, isFalse);
        async.elapse(const Duration(milliseconds: 1));
        expect(
          s.error,
          isA<BleTimeout>().having((e) => e.operation, 'op', BleTimeoutOperation.mtu),
        );
        expect(platform.count('discoverServices(${_a.value})'), 0);
        expect(platform.count('disconnect(${_a.value})'), 1, reason: 'the link is closed');
        expect(central.sessions, isEmpty);
      });
    });

    test('a fatal timeout while disconnecting fails the op; the session closes once', () {
      timed((async) {
        final s = _Outcome(
          central.connect(
            _a,
            options: const ConnectOptions(operationTimeout: Duration(seconds: 2)),
          ),
        );
        async.flushMicrotasks();
        final order = <String>[];
        track(order, 'a', sessionQueue(s.value!).run('a', never, timeoutOperation: read));
        async.flushMicrotasks();
        platform.disconnectGate = Completer<void>();
        unawaited(s.value!.disconnect());
        async.elapse(const Duration(seconds: 2));
        expect(order, ['a BleTimeout']);
        expect(s.value!.state, SessionState.disconnecting);
        platform.disconnectGate!.complete();
        async.flushMicrotasks();
        expect(s.value!.state, SessionState.closed);
        expect(platform.count('disconnect(${_a.value})'), 1);
      });
    });

    test("one session's timeout does not touch another session's queue (B-CN-10)", () {
      timed((async) {
        const options = ConnectOptions(operationTimeout: Duration(seconds: 2));
        final a = _Outcome(central.connect(_a, options: options));
        final b = _Outcome(central.connect(_b, options: options));
        async.flushMicrotasks();
        final order = <String>[];
        track(order, 'a', sessionQueue(a.value!).run('a', never, timeoutOperation: read));
        track(
          order,
          'b',
          sessionQueue(b.value!).run(
            'b',
            () => Future.delayed(const Duration(seconds: 3), () => 1),
            timeoutOperation: read,
            timeout: const Duration(seconds: 5),
          ),
        );
        async.elapse(const Duration(seconds: 3));
        expect(order, ['a BleTimeout', 'b ok']);
        expect(a.value!.state, SessionState.closed);
        expect(b.value!.state, SessionState.connected);
        unawaited(b.value!.disconnect());
      });
    });
  });

  for (final during in ['MTU request', 'discovery']) {
    test('resetCore during the $during: no native call, connect stays pending', () {
      timed((async) {
        if (during == 'MTU request') {
          platform.mtuGate = Completer<int>();
        } else {
          platform.discoverGate = Completer<List<PlatformService>>();
        }
        final s = _Outcome(central.connect(_a));
        async.flushMicrotasks();
        platform.calls.clear();
        resetCore();
        async.elapse(const Duration(minutes: 1));
        expect(platform.calls, isEmpty);
        expect(s.done, isFalse);
        expect(central.sessions, isEmpty);
      });
    });
  }

  // One native call at a time: after an abort the post-connect step may still be pending natively,
  // so nothing queued meanwhile may be sent.
  test('cancel during discovery: an op queued while connecting is never sent', () {
    timed((async) {
      platform.discoverGate = Completer<List<PlatformService>>();
      final s = _Outcome(central.connect(_a));
      async.flushMicrotasks();
      final queued = _Outcome(
        sessionQueue(central.sessions.single).run('probe', () async {
          platform.calls.add('probe');
          return 1;
        }, timeoutOperation: BleTimeoutOperation.read),
      );
      platform.disconnectGate = Completer<void>();
      unawaited(central.cancelConnect(_a));
      async.flushMicrotasks();
      expect(platform.calls.contains('probe'), isFalse);
      platform.disconnectGate!.complete();
      async.flushMicrotasks();
      expect(s.error, isA<BleCancelled>());
      expect(queued.error, isA<BleDisconnected>());
      expect(platform.calls.contains('probe'), isFalse);
    });
  });

  test('resetCore drops every session without a native call', () {
    timed((async) {
      final s = _Outcome(central.connect(_a));
      async.flushMicrotasks();
      platform.autoLink = false;
      final pending = _Outcome(
        central.connect(_b, options: const ConnectOptions(timeout: Duration(seconds: 5))),
      );
      async.flushMicrotasks();
      expect(central.sessions, hasLength(2));
      platform.calls.clear();
      resetCore();
      async.flushMicrotasks();
      expect(central.sessions, isEmpty);
      expect(platform.calls, isEmpty);
      expect(s.value, isNotNull);
      expect(pending.done, isFalse);
    });
  });
}
