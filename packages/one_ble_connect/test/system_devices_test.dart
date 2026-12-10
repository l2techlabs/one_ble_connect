// Core checks of systemConnectedDevices, knownDevices and systemConnectionEvents not covered by
// the conformance scenarios (T-206b): what is sent natively, mapping, unsupported and argument
// checks before any native call (B-ER-2), the radio check (B-AD-2), native failures (B-ER-1),
// the systemConnectionEvents listen / cancel lifecycle (one native registration shared by every
// listener), the power-off teardown and resetCore.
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
const String _s2 = '0000180f-0000-1000-8000-00805f9b34fb';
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

    test('an ids-only listener gets only its devices', () {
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

    test('listeners share one native registration with the union of their filters', () {
      timed((async) {
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final r2 = _Recorder(
          central.systemConnectionEvents(services: [BleUuid.parse(_s2)], ids: const [_b]),
        );
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'start([$_s2], [A, B])']);
        platform.event('B', connected: true);
        async.flushMicrotasks();
        expect(r1.values, isEmpty, reason: 'B is not in the first listener\'s ids');
        expect(r2.values.single.id, _b);
        unawaited(r2.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native.last, 'start([], [A])', reason: 'narrowed, not stopped');
        unawaited(r1.sub.cancel());
        async.flushMicrotasks();
        expect(platform.native.last, 'stop');
        expect(platform.native.where((c) => c == 'stop'), hasLength(1));
      });
    });

    test('a listener without filters makes the registration unfiltered', () {
      timed((async) {
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final r2 = _Recorder(central.systemConnectionEvents());
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'start([], [])']);
        platform.event('B', connected: true);
        async.flushMicrotasks();
        expect(r2.values.single.id, _b);
        expect(r1.values, isEmpty);
        unawaited(r1.sub.cancel());
        unawaited(r2.sub.cancel());
      });
    });

    test('cancel while the native start is pending stops after the start completed', () {
      timed((async) {
        platform.startGate = Completer<void>();
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        var cancelled = false;
        unawaited(r.sub.cancel().then((_) => cancelled = true));
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])']);
        expect(cancelled, isFalse);
        platform.startGate!.complete();
        async.flushMicrotasks();
        expect(platform.native, ['start([], [A])', 'stop']);
        expect(cancelled, isTrue);
      });
    });

    test('a failed native stop is logged; cancel still completes', () {
      timed((async) {
        final logs = <BleLogRecord>[];
        final logSub = BleAdapter.instance.logs.listen(logs.add);
        platform.stopError = _error(PlatformErrorCode.unknown);
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        var cancelled = false;
        unawaited(r.sub.cancel().then((_) => cancelled = true));
        async.flushMicrotasks();
        expect(cancelled, isTrue);
        expect(logs.where((l) => l.error is BleUnknownError), hasLength(1));
        unawaited(logSub.cancel());
      });
    });

    test('a native stream error ends every listener with that error and stops native', () {
      timed((async) {
        final r1 = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        final r2 = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        platform.events.addError(_error(PlatformErrorCode.unknown));
        async.flushMicrotasks();
        for (final r in [r1, r2]) {
          expect(r.errors.single, isA<BleUnknownError>());
          expect(r.done, isTrue);
        }
        expect(platform.native.last, 'stop');
      });
    });

    test('power-off: BlePoweredOff, then close, without a native call (B-AD-3)', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final before = platform.native.length;
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(r.errors.single, isA<BlePoweredOff>());
        expect(r.done, isTrue);
        expect(platform.native, hasLength(before), reason: 'the OS dropped the registration');
        // A new listener after power-on registers again.
        platform.emit(PlatformAdapterState.poweredOn);
        final again = _Recorder(central.systemConnectionEvents(ids: const [_b]));
        async.flushMicrotasks();
        expect(platform.native.last, 'start([], [B])');
        unawaited(again.sub.cancel());
      });
    });

    test('power-off while the start is pending ends the listener', () {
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
        expect(platform.native, ['start([], [A])']);
      });
    });

    test('resetCore drops listeners without a native call', () {
      timed((async) {
        final r = _Recorder(central.systemConnectionEvents(ids: const [_a]));
        async.flushMicrotasks();
        final before = platform.native.length;
        resetCore();
        BlePlatform.instance = platform;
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
  });
}
