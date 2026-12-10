// Core BleAdapter checks not covered by the conformance scenarios: initialize-once (B-LC-3
// contract), de-duplication of repeated native states, the B-AD-2 radio wait, the power-off
// teardown hook (B-AD-3), native log forwarding, resetCore, the misconfiguration guard on the
// internal entry points (B-AD-4) and the location-services hook for scan() (B-AD-6).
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

  /// Throw [initializeError] synchronously from initialize (not as a failed future).
  bool initializeThrowsSync = false;

  /// What checkPermissions / requestPermissions answer; null = everything granted.
  PlatformPermissionStatus? permissions;

  /// Runs inside requestPermissions (e.g. "the manager now exists, state becomes known").
  void Function()? onRequest;

  /// Thrown by the next checkPermissions.
  Object? checkError;

  /// The scanForLocation argument of each checkPermissions call.
  final List<bool> checkedForLocation = [];

  /// One completer per getCapabilities call; the test completes them.
  final List<Completer<PlatformCapabilities>> capabilityFetches = [];

  @override
  Future<void> initialize() {
    calls.add('initialize');
    if (initializeError case final e?) {
      initializeError = null;
      if (initializeThrowsSync) throw e;
      return Future.error(e);
    }
    return Future.value();
  }

  @override
  Future<PlatformCapabilities> getCapabilities() {
    final c = Completer<PlatformCapabilities>();
    capabilityFetches.add(c);
    return c.future;
  }

  @override
  Future<PlatformPermissionStatus> checkPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) async {
    calls.add('checkPermissions');
    checkedForLocation.add(scanForLocation);
    if (checkError case final e?) {
      checkError = null;
      throw e;
    }
    return permissions ?? PlatformPermissionStatus(overall: PlatformReadiness.ready, details: {});
  }

  @override
  Future<PlatformPermissionStatus> requestPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) async {
    calls.add('requestPermissions');
    onRequest?.call();
    return permissions ?? PlatformPermissionStatus(overall: PlatformReadiness.ready, details: {});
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

/// Capabilities tagged with [n] (in maxConnections) to tell fetches apart.
PlatformCapabilities _caps(int n) => PlatformCapabilities(
  osVersion: 'android 34',
  central: true,
  peripheral: false,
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
  removeBond: false,
  bondedDeviceList: true,
  bondStateKnown: true,
  systemConnectedDevices: true,
  systemConnectionEvents: true,
  maxConnections: n,
);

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

    test('a synchronously throwing initialize is not cached either', () async {
      platform
        ..initializeError = PlatformException(code: 'boom')
        ..initializeThrowsSync = true;
      await expectLater(adapter.state, throwsA(isA<BleUnknownError>()));
      expect(await adapter.state, AdapterState.poweredOn);
      expect(platform.calls.where((c) => c == 'initialize'), hasLength(2));
    });

    test(
      'states: an initialize failure reaches the listener once; a new listener retries',
      () async {
        platform.initializeError = PlatformException(code: 'boom');
        final errors = <Object>[];
        final sub1 = adapter.states.listen((_) {}, onError: errors.add);
        await pumpEventQueue();
        expect(errors.single, isA<BleUnknownError>());
        final got = <AdapterState>[];
        final sub2 = adapter.states.listen(got.add);
        await pumpEventQueue();
        expect(got, [AdapterState.poweredOn]);
        await sub1.cancel();
        await sub2.cancel();
      },
    );

    test('resetCore resets the adapter: initialize again, log level back to default', () async {
      adapter.logLevel = BleLogLevel.trace;
      await adapter.state;
      resetCore();
      expect(adapter.logLevel, BleLogLevel.warning);
      platform.calls.clear();
      await adapter.state;
      expect(platform.calls, [
        'initialize',
        'checkPermissions', // misconfiguration check, before any OS call (B-AD-4)
        'setNativeLogLevel(3)',
        'getAdapterState',
      ]);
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

  group('capabilities (B-LC-4)', () {
    test('a failed fetch is not cached: the next call fetches again', () async {
      final first = adapter.capabilities();
      await pumpEventQueue();
      platform.capabilityFetches.single.completeError(PlatformException(code: 'boom'));
      await expectLater(first, throwsA(isA<BleUnknownError>()));
      final second = adapter.capabilities();
      await pumpEventQueue();
      expect(platform.capabilityFetches, hasLength(2));
      platform.capabilityFetches.last.complete(_caps(2));
      expect((await second).maxConnections, 2);
      expect((await adapter.capabilities()).maxConnections, 2);
      expect(platform.capabilityFetches, hasLength(2));
    });

    test('a fetch overtaken by poweredOn never becomes the cache', () async {
      final stale = adapter.capabilities();
      await pumpEventQueue();
      platform
        ..emit(PlatformAdapterState.poweredOff)
        ..emit(PlatformAdapterState.poweredOn);
      await pumpEventQueue();
      final fresh = adapter.capabilities();
      await pumpEventQueue();
      expect(platform.capabilityFetches, hasLength(2));
      platform.capabilityFetches.last.complete(_caps(2));
      expect((await fresh).maxConnections, 2);
      // The overtaken fetch fails late: it must not clear the newer cache.
      platform.capabilityFetches.first.completeError(PlatformException(code: 'late'));
      await expectLater(stale, throwsA(isA<BleUnknownError>()));
      expect((await adapter.capabilities()).maxConnections, 2);
      expect(platform.capabilityFetches, hasLength(2));
    });

    test('a fetch overtaken by poweredOn that succeeds late is not cached', () async {
      final stale = adapter.capabilities();
      await pumpEventQueue();
      platform
        ..emit(PlatformAdapterState.poweredOff)
        ..emit(PlatformAdapterState.poweredOn);
      await pumpEventQueue();
      platform.capabilityFetches.first.complete(_caps(1));
      expect((await stale).maxConnections, 1);
      final fresh = adapter.capabilities();
      await pumpEventQueue();
      expect(platform.capabilityFetches, hasLength(2));
      platform.capabilityFetches.last.complete(_caps(2));
      expect((await fresh).maxConnections, 2);
    });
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

  group('unknown state: the core asks once so the manager exists (iOS relaunch, B-LC-2)', () {
    void managerOnRequest() {
      platform.state = PlatformAdapterState.unknown;
      platform.onRequest = () {
        platform.state = PlatformAdapterState.poweredOn;
        scheduleMicrotask(() => platform.states.add(PlatformAdapterState.poweredOn));
      };
    }

    test('prepare() requests when checks pass but the state is unknown, then reports ready', () {
      fakeAsync((async) {
        managerOnRequest();
        BleReadiness? result;
        unawaited(BleAdapter.instance.prepare().then((r) => result = r));
        async.flushMicrotasks();
        expect(result, BleReadiness.ready);
        expect(platform.calls.where((c) => c == 'requestPermissions'), hasLength(1));
      });
    });

    test('requireRadio() requests once when the state is unknown', () {
      fakeAsync((async) {
        managerOnRequest();
        var done = false;
        unawaited(requireRadio().then((_) => done = true));
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(platform.calls.where((c) => c == 'requestPermissions'), hasLength(1));
      });
    });

    test('no request when the state is already known', () async {
      expect(await BleAdapter.instance.prepare(), BleReadiness.ready);
      await requireRadio();
      expect(platform.calls, isNot(contains('requestPermissions')));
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

    test('handlers run before states listeners hear the change', () async {
      final order = <String>[];
      onPowerOff(() => order.add('handler'));
      final sub = adapter.states.listen((s) => order.add('listener ${s.name}'));
      await pumpEventQueue();
      platform.emit(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      expect(order, ['listener poweredOn', 'handler', 'listener poweredOff']);
      await sub.cancel();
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

    test('native records are filtered by logLevel (B-LG-1)', () async {
      final records = <BleLogRecord>[];
      final sub = adapter.logs.listen(records.add);
      await adapter.state;
      await pumpEventQueue();
      records.clear();
      platform.logs
        ..add(PlatformLogRecord(level: 0, message: 'trace'))
        ..add(PlatformLogRecord(level: 4, message: 'error'));
      await pumpEventQueue();
      expect(records.map((r) => (r.level, r.message)), [(BleLogLevel.error, 'error')]);
      records.clear();
      adapter.logLevel = BleLogLevel.off;
      platform.logs
        ..add(PlatformLogRecord(level: 0, message: 'trace'))
        ..add(PlatformLogRecord(level: 4, message: 'error'));
      await pumpEventQueue();
      expect(records, isEmpty);
      await sub.cancel();
    });

    test('a native log stream error is logged at warning; its end stops nothing else', () async {
      final records = <BleLogRecord>[];
      final sub = adapter.logs.listen(records.add);
      await adapter.state;
      platform.logs.addError(PlatformException(code: 'channel'));
      await pumpEventQueue();
      expect(
        records.where((r) => r.level == BleLogLevel.warning).single.error,
        isA<PlatformException>(),
      );
      await platform.logs.close();
      platform.emit(PlatformAdapterState.poweredOff);
      await pumpEventQueue();
      expect(await adapter.state, AdapterState.poweredOff);
      await sub.cancel();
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

  group('misconfiguration guard (B-AD-4)', () {
    PlatformPermissionStatus misconfigured([String? fix]) => PlatformPermissionStatus(
      overall: PlatformReadiness.misconfigured,
      details: {},
      misconfiguration: fix,
    );

    test('the internal entry points throw BleMisconfigured before any OS call', () async {
      platform.permissions = misconfigured('add BLUETOOTH_SCAN to the manifest');
      final fix = isA<BleMisconfigured>().having(
        (e) => e.fix,
        'fix',
        'add BLUETOOTH_SCAN to the manifest',
      );
      await expectLater(corePlatform(), throwsA(fix));
      await expectLater(requireRadio(), throwsA(fix));
      await expectLater(requireLocationServices(), throwsA(fix));
      expect(await adapter.prepare(), BleReadiness.misconfigured);
      expect(platform.calls.toSet(), {'initialize', 'checkPermissions'});
    });

    test('without a fix text from native there is still one', () async {
      platform.permissions = misconfigured();
      await expectLater(
        adapter.state,
        throwsA(isA<BleMisconfigured>().having((e) => e.fix, 'fix', isNotEmpty)),
      );
    });

    test('is checked again on the next use (not cached)', () async {
      platform.permissions = misconfigured('fix');
      await expectLater(adapter.state, throwsA(isA<BleMisconfigured>()));
      platform.permissions = null;
      expect(await adapter.state, AdapterState.poweredOn);
      expect(platform.calls.where((c) => c == 'initialize'), hasLength(2));
    });

    test('a failing check is a BleException and fails initialization (B-ER-1)', () async {
      platform.checkError = PlatformException(code: 'boom');
      await expectLater(adapter.state, throwsA(isA<BleUnknownError>()));
      expect(await adapter.state, AdapterState.poweredOn);
      platform.checkError = PlatformException(code: 'boom');
      await expectLater(adapter.checkPermissions(), throwsA(isA<BleUnknownError>()));
      platform.checkError = PlatformException(code: 'boom');
      await expectLater(adapter.prepare(), throwsA(isA<BleUnknownError>()));
    });
  });

  group('location services for scan() (B-AD-6)', () {
    final off = PlatformPermissionStatus(
      overall: PlatformReadiness.locationServicesOff,
      details: {'ACCESS_FINE_LOCATION': PlatformPermissionState.granted},
    );

    test('locationServicesOff → BlePermissionDenied([LOCATION_SERVICES])', () async {
      await requireLocationServices();
      platform.permissions = off;
      await expectLater(
        requireLocationServices(),
        throwsA(
          isA<BlePermissionDenied>()
              .having((e) => e.permissions, 'permissions', ['LOCATION_SERVICES'])
              .having((e) => e.permanent, 'permanent', isFalse),
        ),
      );
      platform.permissions = null;
      await requireLocationServices();
    });

    test('checks with the scanForLocation of the last request or prepare', () async {
      await requireLocationServices();
      expect(platform.checkedForLocation.last, isFalse);
      await adapter.prepare(scanForLocation: true);
      await requireLocationServices();
      expect(platform.checkedForLocation.last, isTrue);
      await adapter.checkPermissions();
      expect(platform.checkedForLocation.last, isTrue, reason: 'checkPermissions keeps it');
      await adapter.requestPermissions();
      await requireLocationServices();
      expect(platform.checkedForLocation.last, isFalse);
    });

    test('other permission results are left to the native call', () async {
      platform.permissions = PlatformPermissionStatus(
        overall: PlatformReadiness.permissionDenied,
        details: {'BLUETOOTH_SCAN': PlatformPermissionState.denied},
      );
      await requireLocationServices();
    });
  });
}
