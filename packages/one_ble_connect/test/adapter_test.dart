// Core BleAdapter checks not covered by the conformance scenarios: initialize-once (B-LC-3
// contract), de-duplication of repeated native states, the B-AD-2 radio wait, the power-off
// teardown hook (B-AD-3), native log forwarding and resetCore.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/adapter.dart';
import 'package:one_ble_connect/src/testing_hooks.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// A minimal scripted bridge. Its controllers live as long as the test.
// ignore_for_file: close_sinks
final class _Platform extends BlePlatform {
  PlatformAdapterState state = PlatformAdapterState.poweredOn;
  final List<String> calls = [];
  final StreamController<PlatformAdapterState> states = StreamController.broadcast();
  final StreamController<PlatformLogRecord> logs = StreamController.broadcast();
  Object? initializeError;

  @override
  Future<void> initialize() async {
    calls.add('initialize');
    if (initializeError case final e?) {
      initializeError = null;
      throw e;
    }
  }

  @override
  Future<PlatformAdapterState> getAdapterState() async {
    calls.add('getAdapterState');
    return state;
  }

  @override
  Future<void> setNativeLogLevel(int level) async => calls.add('setNativeLogLevel($level)');

  @override
  Future<void> openSettings(PlatformSettingsPage page) async => calls.add('openSettings');

  @override
  Stream<PlatformAdapterState> get adapterStates => states.stream;

  @override
  Stream<PlatformLogRecord> get nativeLogs => logs.stream;

  void emit(PlatformAdapterState s) {
    state = s;
    states.add(s);
  }
}

void main() {
  late _Platform platform;
  final adapter = BleAdapter.instance;

  setUp(() {
    resetCore();
    platform = _Platform();
    BlePlatform.instance = platform;
  });
  tearDown(resetCore);

  group('initialize (B-LC-3 contract)', () {
    test(
      'is called once, before any other platform call, also for concurrent first uses',
      () async {
        await Future.wait([adapter.state, adapter.state, adapter.openSettings()]);
        await adapter.state;
        expect(platform.calls.first, 'initialize');
        expect(platform.calls.where((c) => c == 'initialize'), hasLength(1));
      },
    );

    test('a failure is a BleException and the next use retries', () async {
      platform.initializeError = PlatformException(code: 'boom');
      await expectLater(adapter.state, throwsA(isA<BleUnknownError>()));
      expect(await adapter.state, AdapterState.poweredOn);
      expect(platform.calls.where((c) => c == 'initialize'), hasLength(2));
    });

    test('resetCore resets the adapter: initialize again, log level back to default', () async {
      adapter.logLevel = BleLogLevel.trace;
      await adapter.state;
      resetCore();
      expect(adapter.logLevel, BleLogLevel.warning);
      platform.calls.clear();
      await adapter.state;
      expect(platform.calls, ['initialize', 'setNativeLogLevel(3)', 'getAdapterState']);
    });
  });

  test('repeated native states are de-duplicated (B-AD-1)', () async {
    final got = <AdapterState>[];
    final sub = adapter.states.listen(got.add);
    await pumpEventQueue();
    platform
      ..emit(PlatformAdapterState.poweredOn)
      ..emit(PlatformAdapterState.poweredOff)
      ..emit(PlatformAdapterState.poweredOff)
      ..emit(PlatformAdapterState.poweredOn);
    await pumpEventQueue();
    expect(got, [AdapterState.poweredOn, AdapterState.poweredOff, AdapterState.poweredOn]);
    await sub.cancel();
  });

  group('requireRadio (B-AD-2)', () {
    test('poweredOn passes at once; poweredOff and unauthorized fail at once', () async {
      await requireRadio();
      platform.emit(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      await expectLater(requireRadio(), throwsA(isA<BlePoweredOff>()));
      platform.emit(PlatformAdapterState.unauthorized);
      await pumpEventQueue();
      await expectLater(requireRadio(), throwsA(isA<BlePermissionDenied>()));
    });

    test('unknown: waits exactly 2 s, then BlePoweredOff', () {
      fakeAsync((async) {
        platform.state = PlatformAdapterState.unknown;
        Object? error;
        unawaited(requireRadio().catchError((Object e) => error = e));
        async.elapse(const Duration(milliseconds: 1999));
        expect(error, isNull);
        async.elapse(const Duration(milliseconds: 1));
        expect(error, isA<BlePoweredOff>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('unknown, then unauthorized → BlePermissionDenied when it arrives', () {
      fakeAsync((async) {
        platform.state = PlatformAdapterState.unknown;
        Object? error;
        unawaited(requireRadio().catchError((Object e) => error = e));
        async.elapse(const Duration(milliseconds: 500));
        platform.emit(PlatformAdapterState.unauthorized);
        async.flushMicrotasks();
        expect(error, isA<BlePermissionDenied>());
        expect(async.pendingTimers, isEmpty);
      });
    });

    test('unknown, then poweredOn → passes', () {
      fakeAsync((async) {
        platform.state = PlatformAdapterState.unknown;
        var passed = false;
        unawaited(requireRadio().then((_) => passed = true));
        async.elapse(const Duration(milliseconds: 300));
        platform.emit(PlatformAdapterState.poweredOn);
        async.flushMicrotasks();
        expect(passed, isTrue);
      });
    });
  });

  group('power-off teardown hook (B-AD-3)', () {
    test('runs each handler once when the adapter leaves poweredOn, in order', () async {
      final ran = <String>[];
      onPowerOff(() => ran.add('a'));
      onPowerOff(() => ran.add('b'));
      await adapter.state;
      platform.emit(PlatformAdapterState.turningOff);
      await pumpEventQueue();
      expect(ran, ['a', 'b']);
      platform
        ..emit(PlatformAdapterState.poweredOff)
        ..emit(PlatformAdapterState.turningOn);
      await pumpEventQueue();
      expect(ran, ['a', 'b'], reason: 'only on leaving poweredOn');
      platform
        ..emit(PlatformAdapterState.poweredOn)
        ..emit(PlatformAdapterState.unknown);
      await pumpEventQueue();
      expect(ran, ['a', 'b', 'a', 'b'], reason: 'again after the next poweredOn');
    });

    test('handlers see the new state', () async {
      AdapterState? seen;
      onPowerOff(() => unawaited(adapter.state.then((s) => seen = s)));
      await adapter.state;
      platform.emit(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      expect(seen, AdapterState.poweredOff);
    });

    test('not run when the first known state is not poweredOn', () async {
      var ran = 0;
      onPowerOff(() => ran++);
      platform.state = PlatformAdapterState.poweredOff;
      await adapter.state;
      await pumpEventQueue();
      expect(ran, 0);
    });

    test(
      'the returned function unregisters; a throwing handler is logged, others still run',
      () async {
        final ran = <String>[];
        final records = <BleLogRecord>[];
        final sub = adapter.logs.listen(records.add);
        final remove = onPowerOff(() => ran.add('removed'));
        onPowerOff(() => throw StateError('bug'));
        onPowerOff(() => ran.add('kept'));
        remove();
        await adapter.state;
        platform.emit(PlatformAdapterState.poweredOff);
        await pumpEventQueue();
        expect(ran, ['kept']);
        expect(records.where((r) => r.level == BleLogLevel.error).single.error, isA<StateError>());
        await sub.cancel();
      },
    );

    test('resetCore drops registered handlers', () async {
      var ran = 0;
      onPowerOff(() => ran++);
      resetCore();
      BlePlatform.instance = platform;
      await adapter.state;
      platform.emit(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      expect(ran, 0);
    });
  });

  group('logs (api.md §9)', () {
    test('logLevel is pushed to native (index; off = 5), on init and on change', () async {
      adapter.logLevel = BleLogLevel.debug;
      await adapter.state;
      adapter.logLevel = BleLogLevel.off;
      await pumpEventQueue();
      expect(platform.calls.where((c) => c.startsWith('setNativeLogLevel')), [
        'setNativeLogLevel(1)',
        'setNativeLogLevel(5)',
      ]);
    });

    test('native records are forwarded with level, category and device', () async {
      adapter.logLevel = BleLogLevel.trace;
      final records = <BleLogRecord>[];
      final sub = adapter.logs.listen(records.add);
      await adapter.state;
      platform.logs
        ..add(PlatformLogRecord(level: 4, message: 'gatt 133', deviceId: 'AA'))
        ..add(PlatformLogRecord(level: 0, message: 'tick'));
      await pumpEventQueue();
      final native = records.where((r) => r.category.startsWith('native.')).toList();
      expect(native.map((r) => r.level), [BleLogLevel.error, BleLogLevel.trace]);
      expect(native.first.message, 'gatt 133');
      expect(native.first.deviceId, const DeviceId('AA'));
      expect(native.first.category, 'native.android');
      await sub.cancel();
    });
  });
}
