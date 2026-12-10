// Core checks of systemConnectedDevices, knownDevices and systemConnectionEvents not covered by
// the conformance scenarios (T-206b): what is sent natively, mapping, unsupported and argument
// checks before any native call (B-ER-2), the radio check (B-AD-2), native failures (B-ER-1),
// the systemConnectionEvents listen / cancel lifecycle (a broadcast stream per call; one filter at
// a time, shared by the calls with that filter: B-CN-11), the power-off teardown and resetCore.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/testing_hooks.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// A scripted bridge for the system-device calls. Its controllers live as long as the test.
// ignore_for_file: close_sinks
final class _Platform extends BlePlatform {
  PlatformAdapterState state = PlatformAdapterState.poweredOn;
  final List<String> calls = [];
  final StreamController<PlatformAdapterState> states = StreamController.broadcast();
  final StreamController<PlatformSystemConnectionEvent> events = StreamController.broadcast();

  /// Capability overrides (api.md §2.1 names); everything else is true.
  Map<String, bool> caps = {};

  /// PlatformCapabilities.osVersion: `<platform> <version>`.
  String osVersion = 'ios 18.2';

  List<PlatformDevice> devices = [];

  /// Thrown by the next system-device call / startSystemConnectionEvents / stop.
  Object? callError;
  Object? startError;
  Object? stopError;

  /// When set, startSystemConnectionEvents completes only when the test completes it.
  Completer<void>? startGate;

  /// When set, stopSystemConnectionEvents completes only when the test completes it.
  Completer<void>? stopGate;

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
  Future<PlatformCapabilities> getCapabilities() async {
    bool c(String name) => caps[name] ?? true;
    return PlatformCapabilities(
      osVersion: osVersion,
      central: true,
      peripheral: true,
      requestEnable: true,
      scan: true,
      scanModeHonoured: true,
      scanFilterAddress: true,
      extendedAdvertisingScan: true,
      codedPhyScan: true,
      legacyOnlyScan: true,
      rawAdvertisementBytes: true,
      foregroundScanPausesInBackground: false,
      systemAutoReconnect: true,
      connectionPriority: true,
      phy2M: true,
      phyCoded: true,
      mtuRequest: true,
      connectionRssi: true,
      reliableWrite: true,
      servicesChangedEvent: true,
      subscribeModeChoice: true,
      bond: true,
      removeBond: true,
      bondedDeviceList: true,
      bondStateKnown: true,
      systemConnectedDevices: c('systemConnectedDevices'),
      systemConnectionEvents: c('systemConnectionEvents'),
    );
  }

  Future<List<PlatformDevice>> _devices(String call) async {
    calls.add(call);
    if (callError case final e?) {
      callError = null;
      throw e;
    }
    return devices;
  }

  @override
  Future<List<PlatformDevice>> systemConnectedDevices(List<String> serviceUuids) =>
      _devices('systemConnectedDevices($serviceUuids)');

  @override
  Future<List<PlatformDevice>> knownDevices(List<String> deviceIds) =>
      _devices('knownDevices($deviceIds)');

  @override
  Future<void> startSystemConnectionEvents(
    List<String> serviceUuids,
    List<String> deviceIds,
  ) async {
    calls.add('start($serviceUuids, $deviceIds)');
    await startGate?.future;
    if (startError case final e?) {
      startError = null;
      throw e;
    }
  }

  @override
  Future<void> stopSystemConnectionEvents() async {
    calls.add('stop');
    await stopGate?.future;
    if (stopError case final e?) {
      stopError = null;
      throw e;
    }
  }

  @override
  Stream<PlatformAdapterState> get adapterStates => states.stream;

  @override
  Stream<PlatformSystemConnectionEvent> get systemConnectionEvents => events.stream;

  @override
  Stream<PlatformLogRecord> get nativeLogs => const Stream.empty();

  void emit(PlatformAdapterState s) {
    state = s;
    states.add(s);
  }

  void event(String id, {required bool connected}) =>
      events.add(PlatformSystemConnectionEvent(deviceId: id, connected: connected));

  /// The calls other than the adapter set-up.
  List<String> get native => [
    for (final c in calls)
      if (c != 'initialize') c,
  ];
}

PlatformException _error(PlatformErrorCode code) => PlatformException(
  code: code.name,
  message: code.name,
  details: PlatformErrorDetails(code: code, nativeDomain: 'test'),
);

const String _s1 = '0000180d-0000-1000-8000-00805f9b34fb';
const DeviceId _a = DeviceId('A');
const DeviceId _b = DeviceId('B');

/// Records a stream's events, errors and done.
final class _Recorder<T> {
  _Recorder(Stream<T> stream) {
    sub = stream.listen(values.add, onError: errors.add, onDone: () => done = true);
  }

  /// Cancelled by the tests, or ended by the stream.
  // ignore: cancel_subscriptions
  late final StreamSubscription<T> sub;
  final List<T> values = [];
  final List<Object> errors = [];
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

  group('systemConnectedDevices', () {
    test('sends the services and maps the devices', () async {
      platform.devices = [
        PlatformDevice(deviceId: 'A', name: 'Heart'),
        PlatformDevice(deviceId: 'B'),
      ];
      final services = [BleUuid.parse(_s1)];
      final devices = await central.systemConnectedDevices(withServices: services);
      expect(platform.native, ['systemConnectedDevices([$_s1])']);
      expect(devices.map((d) => (d.id, d.name)), [(_a, 'Heart'), (_b, null)]);
      expect(() => devices.add(devices.first), throwsUnsupportedError, reason: 'unmodifiable');
    });

    test('iOS: empty withServices is a BleInvalidArgument before any native call', () async {
      await expectLater(central.systemConnectedDevices(), throwsA(isA<BleInvalidArgument>()));
      expect(platform.native, isEmpty);
    });

    test('Android: empty withServices asks for every connected device', () async {
      platform.osVersion = 'android 34';
      expect(await central.systemConnectedDevices(), isEmpty);
      expect(platform.native, ['systemConnectedDevices([])']);
    });

    test('capability false → BleNotSupported before any native call (B-ER-2)', () async {
      platform.caps = {'systemConnectedDevices': false};
      await expectLater(
        central.systemConnectedDevices(withServices: [BleUuid.parse(_s1)]),
        throwsA(
          isA<BleNotSupported>().having((e) => e.feature, 'feature', 'systemConnectedDevices'),
        ),
      );
      expect(platform.native, isEmpty);
    });

    test('radio off → BlePoweredOff before any native call (B-AD-2)', () async {
      platform.state = PlatformAdapterState.poweredOff;
      await expectLater(
        central.systemConnectedDevices(withServices: [BleUuid.parse(_s1)]),
        throwsA(isA<BlePoweredOff>()),
      );
      expect(platform.native, isEmpty);
    });

    test('a native failure is a BleException (B-ER-1)', () async {
      platform.callError = _error(PlatformErrorCode.unknown);
      await expectLater(
        central.systemConnectedDevices(withServices: [BleUuid.parse(_s1)]),
        throwsA(isA<BleUnknownError>()),
      );
    });
  });

  group('knownDevices', () {
    test('sends the ids and maps the devices', () async {
      platform.devices = [PlatformDevice(deviceId: 'A', name: 'Heart')];
      final devices = await central.knownDevices(const [_a, _b]);
      expect(platform.native, ['knownDevices([A, B])']);
      expect(devices.single.id, _a);
      expect(devices.single.name, 'Heart');
    });

    test('radio off → BlePoweredOff before any native call (B-AD-2)', () async {
      platform.state = PlatformAdapterState.poweredOff;
      await expectLater(central.knownDevices(const [_a]), throwsA(isA<BlePoweredOff>()));
      expect(platform.native, isEmpty);
    });

    test('unauthorized → BlePermissionDenied before any native call (B-AD-2)', () async {
      platform.state = PlatformAdapterState.unauthorized;
      await expectLater(central.knownDevices(const [_a]), throwsA(isA<BlePermissionDenied>()));
      expect(platform.native, isEmpty);
    });

    test('a native failure is a BleException (B-ER-1)', () async {
      platform.callError = StateError('boom');
      await expectLater(central.knownDevices(const [_a]), throwsA(isA<BleUnknownError>()));
    });
  });

  group('systemConnectionEvents', () {
    test('starts native on listen with the filters, maps events, stops on cancel', () {
      timed((async) {
        final r = _Recorder(
          central.systemConnectionEvents(services: [BleUuid.parse(_s1)], ids: const [_a]),
        );
        async.flushMicrotasks();
        expect(platform.native, ['start([$_s1], [A])']);
        platform
          ..event('A', connected: true)
          ..event('A', connected: false);
        async.flushMicrotasks();
        expect(r.values.map((e) => (e.id, e.connected)), [(_a, true), (_a, false)]);
        expect(r.errors, isEmpty);
        unawaited(r.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native.last, 'stop');
      });
    });

    test('nothing native happens before the first listen', () {
      timed((async) {
        central.systemConnectionEvents(ids: const [_a]);
        async.flushMicrotasks();
        expect(platform.native, isEmpty);
      });
    });

    test('capability false → BleNotSupported, then close, no native call (B-ER-2)', () {
      timed((async) {
        platform.caps = {'systemConnectionEvents': false};
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        expect(r.errors.single, isA<BleNotSupported>());
        expect(r.done, isTrue);
        expect(platform.native, isEmpty);
      });
    });

    test('neither services nor ids → BleInvalidArgument, then close, no native call', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents());
        async.flushMicrotasks();
        expect(r.errors.single, isA<BleInvalidArgument>());
        expect(r.done, isTrue);
        expect(platform.native, isEmpty);
      });
    });

    test('a native start failure is one error event, then close; nothing to stop', () {
      timed((async) {
        platform.startError = _error(PlatformErrorCode.notSupported);
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        expect(r.errors.single, isA<BleNotSupported>());
        expect(r.done, isTrue);
        expect(platform.native, ['start([], [A])']);
      });
    });

    test('a failed native start ends every listener of the registration', () {
      timed((async) {
        platform
          ..startGate = Completer<void>()
          ..startError = _error(PlatformErrorCode.unknown);
        final stream = central.systemConnectionEvents(ids: const [_a]);
        final r1 = _Recorder(stream);
        final r2 = _Recorder(stream);
        final r3 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        platform.startGate!.complete();
        async.flushMicrotasks();
        for (final r in [r1, r2, r3]) {
          expect(r.errors.single, isA<BleUnknownError>());
          expect(r.done, isTrue);
        }
        expect(platform.native, ['start([], [A])'], reason: 'one start, nothing to stop');
        // Nothing is left behind: a new call registers anew.
        final again = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(platform.native.last, 'start([], [B])');
        unawaited(again.sub.cancel());
      });
    });

    test('radio off at listen → BlePoweredOff, then close, no native call', () {
      timed((async) {
        platform.state = PlatformAdapterState.poweredOff;
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        expect(r.errors.single, isA<BlePoweredOff>());
        expect(r.done, isTrue);
        expect(platform.native, isEmpty);
      });
    });

    test('with ids only, events are filtered exactly by the ids', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        platform
          ..event('B', connected: true)
          ..event('A', connected: true);
        async.flushMicrotasks();
        expect(r.values.map((e) => e.id), [_a]);
        unawaited(r.sub.cancel());
      });
    });

    test('with services, every event native reports is forwarded (services match natively)', () {
      timed((async) {
        final r = _Recorder(
          central.systemConnectionEvents(services: [BleUuid.parse(_s1)], ids: const [_a]),
        );
        async.flushMicrotasks();
        platform.event('B', connected: true);
        async.flushMicrotasks();
        expect(r.values.map((e) => e.id), [_b]);
        unawaited(r.sub.cancel());
      });
    });

    test('the returned stream is broadcast: every listener gets the events (api.md §0.3)', () {
      timed((async) {
        final stream = central.systemConnectionEvents(ids: const [_a]);
        expect(stream.isBroadcast, isTrue);
        final r1 = _Recorder(stream);
        final r2 = _Recorder(stream);
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])'], reason: 'the first listen registers');
        platform.event('A', connected: true);
        async.flushMicrotasks();
        expect(r1.values.single.id, _a);
        expect(r2.values.single.id, _a);
        unawaited(r1.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])'], reason: 'a listener is left');
        platform.event('A', connected: false);
        async.flushMicrotasks();
        expect(r2.values.map((e) => e.connected), [true, false]);
        unawaited(r2.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop'], reason: 'the last cancel ends');
        // Listening again registers again.
        final r3 = _Recorder(stream);
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop', 'start([], [A])']);
        unawaited(r3.sub.cancel());
      });
    });

    test('calls with the same filter share one native registration (B-CN-11)', () {
      timed((async) {
        final s = BleUuid.parse(_s1);
        final r1 = _Recorder(central.systemConnectionEvents(services: [s], ids: const [_a, _b]));
        async.flushMicrotasks();
        final r2 = _Recorder(central.systemConnectionEvents(services: [s], ids: const [_b, _a]));
        async.flushMicrotasks();
        expect(platform.native, ['start([$_s1], [A, B])'], reason: 'same sets, one start');
        platform.event('B', connected: true);
        async.flushMicrotasks();
        expect(r1.values.single.id, _b);
        expect(r2.values.single.id, _b);
        unawaited(r1.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native, hasLength(1), reason: 'the other call still listens');
        unawaited(r2.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native.last, 'stop');
      });
    });

    test('another filter while one is active → BleInvalidState, close, no native call '
        '(B-CN-11)', () {
      timed((async) {
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final r2 = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(r2.errors.single, isA<BleInvalidState>());
        expect(r2.done, isTrue);
        expect(platform.native, ['start([], [A])']);
        platform.event('A', connected: true);
        async.flushMicrotasks();
        expect(r1.values.single.id, _a, reason: 'the active registration is untouched');
        expect(r1.done, isFalse);
        // Once it ended, another filter registers.
        unawaited(r1.sub.cancel());
        async.flushMicrotasks();
        final r3 = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop', 'start([], [B])']);
        unawaited(r3.sub.cancel());
      });
    });

    test('another filter while the first start is still pending → BleInvalidState', () {
      timed((async) {
        platform.startGate = Completer<void>();
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        final r2 = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(r2.errors.single, isA<BleInvalidState>());
        platform.startGate!.complete();
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])']);
        expect(r1.errors, isEmpty);
        unawaited(r1.sub.cancel());
      });
    });

    test('cancel while the native start is pending stops after the start completed', () {
      timed((async) {
        platform.startGate = Completer<void>();
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        unawaited(r.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])']);
        platform.startGate!.complete();
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop']);
      });
    });

    test('a failed native stop is logged at warning; cancel completes', () async {
      // Real time: a broadcast subscription's cancel future is not driven by fake time.
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(Duration.zero);
        }
      }

      final logs = <BleLogRecord>[];
      final logSub = BleAdapter.instance.logs.listen(logs.add);
      platform.stopError = _error(PlatformErrorCode.unknown);
      final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
      await settle();
      await r.sub.cancel();
      await settle();
      expect(platform.native, ['start([], [A])', 'stop']);
      final failed = logs.where((l) => l.error is BleUnknownError).toList();
      expect(failed, hasLength(1));
      expect(failed.single.level, BleLogLevel.warning);
      // The next call registers normally.
      final again = _Recorder(central.systemConnectionEvents(ids: const [_a]));
      await settle();
      expect(platform.native.last, 'start([], [A])');
      await again.sub.cancel();
      await logSub.cancel();
    });

    test('a native stream error ends every listener with that error and stops native', () {
      timed((async) {
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        final r2 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        platform.events.addError(_error(PlatformErrorCode.unknown));
        async.flushMicrotasks();
        for (final r in [r1, r2]) {
          expect(r.errors.single, isA<BleUnknownError>());
          expect(r.done, isTrue);
        }
        expect(platform.native, ['start([], [A])', 'stop']);
      });
    });

    test('power-off: BlePoweredOff, then close; native stop best-effort, not waited for '
        '(B-AD-3)', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        platform.stopGate = Completer<void>();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(r.errors.single, isA<BlePoweredOff>());
        expect(r.done, isTrue, reason: 'closed while the stop is still pending');
        expect(platform.native, ['start([], [A])', 'stop']);
        platform.stopGate!.complete();
        // A new listener after power-on registers again.
        platform.emit(PlatformAdapterState.poweredOn);
        final again = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(platform.native.last, 'start([], [B])');
        unawaited(again.sub.cancel());
      });
    });

    test('power-off while the start is pending ends the listener; stop follows the start', () {
      timed((async) {
        platform.startGate = Completer<void>();
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(r.errors.single, isA<BlePoweredOff>());
        expect(r.done, isTrue);
        platform.startGate!.complete();
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop']);
      });
    });

    test('resetCore closes the listeners without a native call', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final before = platform.native.length;
        resetCore();
        BlePlatform.instance = platform;
        async.flushMicrotasks();
        expect(r.done, isTrue);
        expect(r.errors, isEmpty);
        platform.event('A', connected: true);
        async.flushMicrotasks();
        expect(r.values, isEmpty);
        expect(platform.native, hasLength(before));
        // A fresh core registers anew.
        final again = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(platform.native.last, 'start([], [B])');
        unawaited(again.sub.cancel());
      });
    });

    test('resetCore closes a listener whose start is pending', () {
      timed((async) {
        platform.startGate = Completer<void>();
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        resetCore();
        BlePlatform.instance = platform;
        async.flushMicrotasks();
        expect(r.done, isTrue);
        platform.startGate!.complete();
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])']);
        expect(r.errors, isEmpty);
      });
    });
  });
}
