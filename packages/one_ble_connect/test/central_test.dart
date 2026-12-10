// Core BleCentral.scan checks not covered by the conformance scenarios: scanId filtering of late
// events, stop-before-restart ordering (B-SC-1), the power-off teardown (B-AD-3, scan part),
// cancel / timeout while the native start is pending, unsupported options before any native call
// (B-SC-8, B-ER-2), what is sent natively (B-SC-3), result mapping, filter argument checks and
// resetCore.
import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/testing_hooks.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// A scripted bridge for scanning. Its controllers live as long as the test.
// ignore_for_file: close_sinks
final class _Platform extends BlePlatform {
  PlatformAdapterState state = PlatformAdapterState.poweredOn;
  final List<String> calls = [];
  final StreamController<PlatformAdapterState> states = StreamController.broadcast();
  final StreamController<PlatformScanEvent> events = StreamController.broadcast();
  final List<(int, List<PlatformScanFilter>, PlatformScanSettings)> starts = [];

  /// Capability overrides (api.md §2.1 names); everything else is true.
  Map<String, bool> caps = {};

  /// PlatformCapabilities.osVersion: `<platform> <version>`.
  String osVersion = 'android 34';

  /// When set, startScan / stopScan complete only when the test completes these.
  Completer<void>? startGate;
  Completer<void>? stopGate;

  /// Thrown by the next startScan.
  Object? startError;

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
      scan: c('scan'),
      scanModeHonoured: c('scanModeHonoured'),
      scanFilterAddress: c('scanFilterAddress'),
      extendedAdvertisingScan: c('extendedAdvertisingScan'),
      codedPhyScan: c('codedPhyScan'),
      legacyOnlyScan: c('legacyOnlyScan'),
      rawAdvertisementBytes: c('rawAdvertisementBytes'),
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
      systemConnectedDevices: true,
      systemConnectionEvents: true,
    );
  }

  @override
  Future<void> startScan(
    int scanId,
    List<PlatformScanFilter> filters,
    PlatformScanSettings settings,
  ) async {
    calls.add('startScan($scanId)');
    starts.add((scanId, filters, settings));
    if (startError case final e?) {
      startError = null;
      throw e;
    }
    await startGate?.future;
    calls.add('started($scanId)');
  }

  @override
  Future<void> stopScan() async {
    calls.add('stopScan');
    await stopGate?.future;
    calls.add('stopped');
  }

  @override
  Stream<PlatformAdapterState> get adapterStates => states.stream;

  @override
  Stream<PlatformScanEvent> get scanEvents => events.stream;

  @override
  Stream<PlatformLogRecord> get nativeLogs => const Stream.empty();

  void emit(PlatformAdapterState s) {
    state = s;
    states.add(s);
  }

  void report(int scanId, PlatformScanResult r) =>
      events.add(PlatformScanEvent(scanId: scanId, result: r));

  int get lastScanId => starts.last.$1;
}

const String _svc = '0000fff0-0000-1000-8000-00805f9b34fb';

PlatformScanResult _result(
  String id, {
  int rssi = -50,
  String? name,
  String? localName,
  List<String> services = const [],
  Map<int, Uint8List> manufacturer = const {},
  Map<String, Uint8List> serviceData = const {},
  Uint8List? raw,
}) => PlatformScanResult(
  deviceId: id,
  name: name,
  localName: localName,
  rssi: rssi,
  timestampMicros: 1000,
  serviceUuids: services,
  solicitedServiceUuids: const [],
  manufacturerData: manufacturer,
  serviceData: serviceData,
  primaryPhy: PlatformPhy.le1M,
  secondaryPhy: PlatformPhy.none,
  txPowerLevel: -4,
  connectable: true,
  rawBytes: raw,
);

void main() {
  late _Platform platform;
  final central = BleCentral.instance;

  setUp(() {
    resetCore();
    platform = _Platform();
    BlePlatform.instance = platform;
  });
  tearDown(resetCore);

  /// Listens to a scan and records its events.
  ({
    List<ScanResult> results,
    List<Object> errors,
    bool Function() closed,
    StreamSubscription<ScanResult> sub,
  })
  listen(Stream<ScanResult> s) {
    final results = <ScanResult>[];
    final errors = <Object>[];
    var closed = false;
    // Cancelled by each test.
    // ignore: cancel_subscriptions
    final sub = s.listen(results.add, onError: errors.add, onDone: () => closed = true);
    return (results: results, errors: errors, closed: () => closed, sub: sub);
  }

  test('late events of an earlier scan are ignored (scanId)', () async {
    final a = listen(central.scan());
    await pumpEventQueue();
    final first = platform.lastScanId;
    platform.report(first, _result('d1'));
    await pumpEventQueue();
    expect(a.results.map((r) => r.deviceId.value), ['d1']);
    await a.sub.cancel();

    final b = listen(central.scan());
    await pumpEventQueue();
    final second = platform.lastScanId;
    expect(second, isNot(first));
    platform
      ..report(first, _result('late'))
      ..events.add(
        PlatformScanEvent(
          scanId: first,
          error: PlatformErrorDetails(code: PlatformErrorCode.unknown),
        ),
      )
      ..report(second, _result('d2'));
    await pumpEventQueue();
    expect(b.results.map((r) => r.deviceId.value), ['d2']);
    expect(b.errors, isEmpty);
    expect(b.closed(), isFalse);
    await b.sub.cancel();
  });

  test('cancel stops the native scan; a new scan starts only after the stop completed', () async {
    final a = listen(central.scan());
    await pumpEventQueue();
    platform.stopGate = Completer<void>();
    final cancelled = a.sub.cancel();
    var cancelDone = false;
    unawaited(cancelled.then((_) => cancelDone = true));
    final b = listen(central.scan());
    await pumpEventQueue();
    expect(platform.calls.where((c) => c.startsWith('startScan')), hasLength(1));
    expect(cancelDone, isFalse, reason: 'cancel completes when the native stop did');
    expect(await central.isScanning.first, isTrue, reason: 'native scan not stopped yet');

    platform.stopGate!.complete();
    await pumpEventQueue();
    expect(cancelDone, isTrue);
    expect(platform.calls.where((c) => c != 'initialize'), [
      'startScan(1)',
      'started(1)',
      'stopScan',
      'stopped',
      'startScan(2)',
      'started(2)',
    ]);
    expect(await central.isScanning.first, isTrue);
    await b.sub.cancel();
    expect(await central.isScanning.first, isFalse);
  });

  test('power off: BlePoweredOff, then close; no stopScan; isScanning false (B-AD-3)', () async {
    final s = listen(central.scan());
    await pumpEventQueue();
    expect(await central.isScanning.first, isTrue);
    platform.emit(PlatformAdapterState.poweredOff);
    await pumpEventQueue();
    expect(s.errors, [isA<BlePoweredOff>()]);
    expect(s.closed(), isTrue);
    expect(platform.calls, isNot(contains('stopScan')));
    expect(await central.isScanning.first, isFalse);

    // A later scan registers again: the teardown runs for it too.
    platform.emit(PlatformAdapterState.poweredOn);
    await pumpEventQueue();
    final again = listen(central.scan());
    await pumpEventQueue();
    platform.emit(PlatformAdapterState.poweredOff);
    await pumpEventQueue();
    expect(again.errors, [isA<BlePoweredOff>()]);
    expect(again.closed(), isTrue);
  });

  test('cancel while the native start is pending: stop follows the start', () async {
    platform.startGate = Completer<void>();
    final s = listen(central.scan());
    await pumpEventQueue();
    expect(platform.calls.last, 'startScan(1)');
    final cancelled = s.sub.cancel();
    await pumpEventQueue();
    expect(platform.calls, isNot(contains('stopScan')));
    platform.startGate!.complete();
    await cancelled;
    expect(platform.calls.where((c) => c != 'initialize'), [
      'startScan(1)',
      'started(1)',
      'stopScan',
      'stopped',
    ]);
    expect(await central.isScanning.first, isFalse);
  });

  test('cancel before the native start: no native call at all', () async {
    final s = listen(central.scan());
    await s.sub.cancel();
    await pumpEventQueue();
    expect(platform.calls.where((c) => c.contains('Scan')), isEmpty);
    expect(await central.isScanning.first, isFalse);
  });

  test('timeout closes normally after the native stop, while still starting too', () {
    fakeAsync((async) {
      platform.startGate = Completer<void>();
      final s = listen(central.scan(timeout: const Duration(seconds: 1)));
      async.elapse(const Duration(milliseconds: 999));
      expect(s.closed(), isFalse);
      async.elapse(const Duration(milliseconds: 1));
      expect(s.closed(), isFalse, reason: 'waits for the pending start, then stops');
      platform.startGate!.complete();
      async.flushMicrotasks();
      expect(s.closed(), isTrue);
      expect(s.errors, isEmpty);
      expect(platform.calls.where((c) => c != 'initialize'), [
        'startScan(1)',
        'started(1)',
        'stopScan',
        'stopped',
      ]);
    });
  });

  group('unsupported options fail before any native call (B-SC-8, B-ER-2)', () {
    final cases = <String, (String, Stream<ScanResult> Function())>{
      'legacyOnly': (
        'legacyOnlyScan',
        () => central.scan(options: const ScanOptions(legacyOnly: true)),
      ),
      'phy leCoded': (
        'codedPhyScan',
        () => central.scan(options: const ScanOptions(phy: ScanPhy.leCoded)),
      ),
      'phy le1M': (
        'legacyOnlyScan', // PHY selection needs extended scanning control (false on iOS)
        () => central.scan(options: const ScanOptions(phy: ScanPhy.le1M)),
      ),
      'address': (
        'scanFilterAddress',
        () => central.scan(filters: const [ScanFilter(address: 'AA:BB:CC:DD:EE:FF')]),
      ),
      'scan': ('scan', central.scan),
    };
    cases.forEach((what, c) {
      test(what, () async {
        platform.caps = {c.$1: false};
        await expectLater(
          c.$2(),
          emitsInOrder(<Object>[emitsError(isA<BleNotSupported>()), emitsDone]),
        );
        expect(platform.calls.where((x) => x.contains('Scan')), isEmpty);
      });
    });

    test('supported non-default options and every ScanMode pass (mode is a hint, H-1)', () async {
      platform.caps = {'scanModeHonoured': false};
      for (final mode in ScanMode.values) {
        final s = listen(
          central.scan(
            options: ScanOptions(mode: mode, legacyOnly: true, phy: ScanPhy.leCoded),
          ),
        );
        await pumpEventQueue();
        expect(s.errors, isEmpty);
        await s.sub.cancel();
      }
    });
  });

  test('every filter and the settings are sent natively (B-SC-3)', () async {
    final s = listen(
      central.scan(
        filters: [
          ScanFilter(
            services: [BleUuid.short(0x180d)],
            name: 'n',
            namePrefix: 'p',
            manufacturerId: 0x59,
            manufacturerData: const [1, 2],
            manufacturerDataMask: const [0xff, 0x0f],
            serviceData: {
              BleUuid.short(0xfff0): const [0xaa],
              BleUuid.short(0xfff1): null,
            },
            deviceIds: const [DeviceId('x')],
            address: 'AA:BB:CC:DD:EE:FF',
          ),
          ScanFilter(serviceData: {BleUuid.short(0xfff2): null}),
        ],
        options: const ScanOptions(
          mode: ScanMode.lowLatency,
          allowDuplicates: true,
          legacyOnly: true,
          phy: ScanPhy.le1M,
        ),
      ),
    );
    await pumpEventQueue();
    final (_, filters, settings) = platform.starts.single;
    expect(filters, hasLength(2));
    final f = filters.first;
    expect(f.serviceUuids, [BleUuid.short(0x180d).value]);
    expect(f.name, isNull, reason: 'name is filtered in Dart only (localName ?? cached name)');
    expect(f.manufacturerId, 0x59);
    expect(f.manufacturerData, [1, 2]);
    expect(f.manufacturerDataMask, [0xff, 0x0f]);
    expect(
      f.serviceDataUuid,
      BleUuid.short(0xfff0).value,
      reason: 'the first entry; the core applies all',
    );
    expect(f.serviceData, [0xaa]);
    expect(f.address, 'AA:BB:CC:DD:EE:FF');
    expect(filters.last.serviceDataUuid, BleUuid.short(0xfff2).value);
    expect(filters.last.serviceData, isNull, reason: 'presence only');
    expect(settings.mode, PlatformScanMode.lowLatency);
    expect(settings.allowDuplicates, isTrue);
    expect(settings.legacyOnly, isTrue);
    expect(settings.phy, PlatformScanPhy.le1M);
    await s.sub.cancel();
  });

  test('address is re-applied against the deviceId, case-insensitively (OR stays exact)', () async {
    final s = listen(
      central.scan(
        filters: const [
          ScanFilter(address: 'aa:bb:cc:dd:ee:01', namePrefix: 'X'),
          ScanFilter(name: 'Other'),
        ],
      ),
    );
    await pumpEventQueue();
    final id = platform.lastScanId;
    platform
      ..report(id, _result('AA:BB:CC:DD:EE:01', localName: 'Xa')) // filter 1, other case
      ..report(id, _result('AA:BB:CC:DD:EE:02', localName: 'Xb')) // passed filter 2 natively only
      ..report(id, _result('AA:BB:CC:DD:EE:03', localName: 'Other')); // filter 2
    await pumpEventQueue();
    expect(s.results.map((r) => r.deviceId.value), ['AA:BB:CC:DD:EE:01', 'AA:BB:CC:DD:EE:03']);
    await s.sub.cancel();
  });

  test('conditions are re-applied in the core: a native superset is narrowed (B-SC-3)', () async {
    final s = listen(
      central.scan(
        filters: [
          const ScanFilter(namePrefix: 'Ab', deviceIds: [DeviceId('a'), DeviceId('b')]),
          ScanFilter(services: [BleUuid.short(0x180d)], name: 'Exact'),
        ],
      ),
    );
    await pumpEventQueue();
    final id = platform.lastScanId;
    platform
      ..report(id, _result('a', localName: 'Abc')) // filter 1
      ..report(id, _result('c', localName: 'Abc')) // id not listed
      ..report(id, _result('b', name: 'Abz')) // OS-cached name counts
      ..report(id, _result('d', localName: 'Exact')) // no service
      ..report(
        id,
        _result('e', localName: 'Exact', services: [BleUuid.short(0x180d).value]),
      ); // filter 2
    await pumpEventQueue();
    expect(s.results.map((r) => r.deviceId.value), ['a', 'b', 'e']);
    await s.sub.cancel();
  });

  test('a ScanResult maps every field; rawBytes null where the capability is false', () async {
    platform.caps = {'rawAdvertisementBytes': false};
    final s = listen(central.scan());
    await pumpEventQueue();
    platform.report(
      platform.lastScanId,
      _result(
        'd',
        name: 'cached',
        localName: 'adv',
        services: [BleUuid.short(0x180d).value],
        manufacturer: {
          0x59: Uint8List.fromList([1]),
        },
        serviceData: {
          BleUuid.short(0xfff0).value: Uint8List.fromList([2]),
        },
        raw: Uint8List.fromList([2, 1, 6]),
      ),
    );
    await pumpEventQueue();
    final r = s.results.single;
    expect(r.deviceId, const DeviceId('d'));
    expect(r.name, 'adv', reason: 'advertised local name first');
    expect(r.rssi, -50);
    expect(r.timestamp, DateTime.fromMicrosecondsSinceEpoch(1000));
    final a = r.advertisement;
    expect(a.localName, 'adv');
    expect(a.serviceUuids, [BleUuid.short(0x180d)]);
    expect(a.solicitedServiceUuids, isEmpty);
    expect(a.manufacturerData, {
      0x59: [1],
    });
    expect(a.serviceData, {
      BleUuid.short(0xfff0): [2],
    });
    expect(a.txPowerLevel, -4);
    expect(a.connectable, isTrue);
    expect(a.rawBytes, isNull);
    expect(a.primaryPhy, AdvertisementPhy.le1M);
    expect(a.secondaryPhy, AdvertisementPhy.none);
    await s.sub.cancel();
  });

  group('filter arguments are checked before scanning (BleInvalidArgument)', () {
    final bad = {
      'data without company id': const ScanFilter(manufacturerData: [1]),
      'mask without data': const ScanFilter(manufacturerId: 1, manufacturerDataMask: [1]),
      'mask length differs': const ScanFilter(
        manufacturerId: 1,
        manufacturerData: [1, 2],
        manufacturerDataMask: [1],
      ),
      'data byte above 255': const ScanFilter(manufacturerId: 1, manufacturerData: [256]),
      'data byte below 0': const ScanFilter(manufacturerId: 1, manufacturerData: [-1]),
      'mask byte above 255': const ScanFilter(
        manufacturerId: 1,
        manufacturerData: [1],
        manufacturerDataMask: [0x100],
      ),
      'company id above 0xFFFF': const ScanFilter(manufacturerId: 0x10000),
      'company id below 0': const ScanFilter(manufacturerId: -1),
      'address not 6 pairs': const ScanFilter(address: 'AA:BB:CC:DD:EE'),
      'address not hex': const ScanFilter(address: 'AA:BB:CC:DD:EE:GG'),
      'address without colons': const ScanFilter(address: 'AABBCCDDEEFF'),
      'address with dashes': const ScanFilter(address: 'AA-BB-CC-DD-EE-FF'),
      'service data byte above 255': ScanFilter(
        serviceData: {
          BleUuid.short(0xfff0): const [256],
        },
      ),
      'service data byte below 0': ScanFilter(
        serviceData: {
          BleUuid.short(0xfff0): const [-1],
        },
      ),
    };
    bad.forEach((what, filter) {
      test(what, () async {
        await expectLater(
          central.scan(filters: [filter]),
          emitsInOrder(<Object>[emitsError(isA<BleInvalidArgument>()), emitsDone]),
        );
        expect(platform.calls.where((x) => x.contains('Scan')), isEmpty);
      });
    });

    test('checked before the radio: BleInvalidArgument even with the adapter off', () async {
      platform.state = PlatformAdapterState.poweredOff;
      await expectLater(
        central.scan(filters: const [ScanFilter(address: 'nope')]),
        emitsInOrder(<Object>[emitsError(isA<BleInvalidArgument>()), emitsDone]),
      );
    });

    test('valid edge values pass', () async {
      final s = listen(
        central.scan(
          filters: [
            const ScanFilter(manufacturerId: 0xffff, manufacturerData: [0, 255]),
            const ScanFilter(address: 'aa:bb:cc:dd:ee:0f'),
            ScanFilter(
              serviceData: {
                BleUuid.parse(_svc): const [0, 255],
              },
            ),
          ],
        ),
      );
      await pumpEventQueue();
      expect(s.errors, isEmpty);
      await s.sub.cancel();
    });
  });

  test('a failing native start is one BleException, then close; isScanning stays false', () async {
    platform.startError = PlatformException(
      code: 'x',
      details: PlatformErrorDetails(code: PlatformErrorCode.unknown),
    );
    final s = listen(central.scan());
    await pumpEventQueue();
    expect(s.errors, [isA<BleException>()]);
    expect(s.closed(), isTrue);
    expect(platform.calls, isNot(contains('stopScan')));
    expect(await central.isScanning.first, isFalse);
    // The slot is free again.
    final again = listen(central.scan());
    await pumpEventQueue();
    expect(again.errors, isEmpty);
    await again.sub.cancel();
  });

  test('an error on the scan event channel is a BleException, then close (B-ER-1)', () async {
    final s = listen(central.scan());
    await pumpEventQueue();
    platform.events.addError(PlatformException(code: 'channel-error'));
    await pumpEventQueue();
    expect(s.errors, [isA<BleUnknownError>()]);
    expect(s.closed(), isTrue);
    expect(platform.calls, contains('stopScan'), reason: 'the native scan may still run');
    expect(await central.isScanning.first, isFalse);
  });

  test('resetCore drops a running scan: isScanning false, a new scan can start', () async {
    final s = listen(central.scan());
    await pumpEventQueue();
    expect(await central.isScanning.first, isTrue);
    resetCore();
    BlePlatform.instance = platform;
    expect(await central.isScanning.first, isFalse);
    final again = listen(central.scan());
    await pumpEventQueue();
    expect(again.errors, isEmpty);
    await again.sub.cancel();
    await s.sub.cancel();
  });
  test('power off while waiting for the earlier stop: BlePoweredOff, no startScan', () async {
    final a = listen(central.scan());
    await pumpEventQueue();
    platform.stopGate = Completer<void>();
    final cancelled = a.sub.cancel();
    final b = listen(central.scan());
    await pumpEventQueue();
    platform.emit(PlatformAdapterState.poweredOff);
    await pumpEventQueue();
    platform.stopGate!.complete();
    await cancelled;
    await pumpEventQueue();
    expect(b.errors, [isA<BlePoweredOff>()]);
    expect(b.closed(), isTrue);
    expect(platform.calls.where((c) => c.startsWith('startScan')), ['startScan(1)']);
    expect(await central.isScanning.first, isFalse);
  });

  test('a malformed native result is logged at warning and dropped (B-ER-1)', () async {
    final logs = <BleLogRecord>[];
    final logSub = BleAdapter.instance.logs.listen(logs.add);
    final s = listen(central.scan());
    await pumpEventQueue();
    final id = platform.lastScanId;
    platform
      ..report(id, _result('bad', services: const ['not-a-uuid']))
      ..report(id, _result('good'));
    await pumpEventQueue();
    expect(s.results.map((r) => r.deviceId.value), ['good']);
    expect(s.errors, isEmpty);
    expect(s.closed(), isFalse);
    expect(logs.where((l) => l.level == BleLogLevel.warning && l.category == 'scan'), hasLength(1));
    await s.sub.cancel();
    await logSub.cancel();
  });

  test('the scan event stream ending while a scan is open: BleUnknownError, close, log', () async {
    final logs = <BleLogRecord>[];
    final logSub = BleAdapter.instance.logs.listen(logs.add);
    final s = listen(central.scan());
    await pumpEventQueue();
    await platform.events.close();
    await pumpEventQueue();
    expect(s.errors, [isA<BleUnknownError>()]);
    expect(s.closed(), isTrue);
    expect(await central.isScanning.first, isFalse);
    expect(logs.where((l) => l.level == BleLogLevel.warning), isNotEmpty);
    await logSub.cancel();
  });

  test('filters are copied when scan() is called: later mutation does not leak', () async {
    final services = [BleUuid.short(0x180d)];
    final filters = [ScanFilter(services: services)];
    final s = listen(central.scan(filters: filters));
    services.clear();
    filters.add(const ScanFilter(name: 'Late'));
    await pumpEventQueue();
    final (id, native, _) = platform.starts.single;
    expect(native, hasLength(1));
    expect(native.single.serviceUuids, [BleUuid.short(0x180d).value]);
    platform
      ..report(id, _result('late', localName: 'Late'))
      ..report(id, _result('svc', services: [BleUuid.short(0x180d).value]));
    await pumpEventQueue();
    expect(s.results.map((r) => r.deviceId.value), ['svc']);
    await s.sub.cancel();
  });

  test('name compares ScanResult.name: localName wins over the cached name', () async {
    final s = listen(central.scan(filters: const [ScanFilter(name: 'B')]));
    await pumpEventQueue();
    final id = platform.lastScanId;
    platform
      ..report(id, _result('a', localName: 'A', name: 'B')) // name is 'A'
      ..report(id, _result('b', name: 'B')); // no local name: cached 'B'
    await pumpEventQueue();
    expect(s.results.map((r) => r.deviceId.value), ['b']);
    await s.sub.cancel();
  });

  group('duplicates (B-SC-4)', () {
    Uint8List b(List<int> x) => Uint8List.fromList(x);

    test('allowDuplicates false: once per device; again only when the data changes', () async {
      final s = listen(central.scan());
      await pumpEventQueue();
      final id = platform.lastScanId;
      platform
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([1]),
            },
          ),
        )
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([1]),
            },
            rssi: -70,
          ),
        ) // rssi is not data
        ..report(id, _result('b'))
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([2]),
            },
          ),
        ) // changed
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([2]),
            },
          ),
        )
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([1]),
            },
          ),
        ) // changed back
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([1]),
            },
            localName: 'A',
          ),
        ) // name added
        ..report(id, _result('b'));
      await pumpEventQueue();
      expect(s.results.map((r) => r.deviceId.value), ['a', 'b', 'a', 'a', 'a']);
      expect(platform.starts.single.$3.allowDuplicates, isFalse);
      await s.sub.cancel();
    });

    test('the order of map entries is not a data change', () async {
      final s = listen(central.scan());
      await pumpEventQueue();
      final id = platform.lastScanId;
      platform
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              1: b([1]),
              2: b([2]),
            },
          ),
        )
        ..report(
          id,
          _result(
            'a',
            manufacturer: {
              2: b([2]),
              1: b([1]),
            },
          ),
        );
      await pumpEventQueue();
      expect(s.results, hasLength(1));
      await s.sub.cancel();
    });

    test('duplicateWindow: again once the window passed since the last emission', () {
      fakeAsync((async) {
        setCoreClock(async.getClock(DateTime(2026)).now);
        final s = listen(
          central.scan(options: const ScanOptions(duplicateWindow: Duration(seconds: 1))),
        );
        async.flushMicrotasks();
        expect(
          platform.starts.single.$3.allowDuplicates,
          isTrue,
          reason: 'the OS must keep reporting (iOS coalesces otherwise)',
        );
        final id = platform.lastScanId;
        final at = <Duration>[];
        s.sub.onData((r) => at.add(async.elapsed));
        for (final ms in [0, 500, 999, 1000, 1500, 1999, 2000, 2999, 3001]) {
          async.elapse(Duration(milliseconds: ms) - async.elapsed);
          platform.report(id, _result('a'));
          async.flushMicrotasks();
        }
        expect(at, const [
          Duration.zero,
          Duration(seconds: 1),
          Duration(seconds: 2),
          Duration(milliseconds: 3001),
        ]);
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    test('duplicateWindow: a data change inside the window is emitted too', () {
      fakeAsync((async) {
        setCoreClock(async.getClock(DateTime(2026)).now);
        final s = listen(
          central.scan(options: const ScanOptions(duplicateWindow: Duration(seconds: 10))),
        );
        async.flushMicrotasks();
        final id = platform.lastScanId;
        platform.report(id, _result('a'));
        async.elapse(const Duration(seconds: 1));
        platform.report(id, _result('a', localName: 'x'));
        async.elapse(const Duration(seconds: 1));
        platform.report(id, _result('a', localName: 'x'));
        async.flushMicrotasks();
        expect(s.results, hasLength(2));
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    test('allowDuplicates true: every report, duplicateWindow has no effect', () async {
      final s = listen(
        central.scan(
          options: const ScanOptions(allowDuplicates: true, duplicateWindow: Duration(hours: 1)),
        ),
      );
      await pumpEventQueue();
      final id = platform.lastScanId;
      for (var i = 0; i < 3; i++) {
        platform.report(id, _result('a'));
      }
      await pumpEventQueue();
      expect(s.results, hasLength(3));
      expect(platform.starts.single.$3.allowDuplicates, isTrue);
      await s.sub.cancel();
    });

    group('duplicateWindow zero or negative → BleInvalidArgument before any native call', () {
      for (final w in const [Duration.zero, Duration(milliseconds: -1)]) {
        test('$w', () async {
          platform.state = PlatformAdapterState.poweredOff;
          await expectLater(
            central.scan(options: ScanOptions(duplicateWindow: w)),
            emitsInOrder(<Object>[emitsError(isA<BleInvalidArgument>()), emitsDone]),
          );
          expect(platform.calls.where((x) => x.contains('Scan')), isEmpty);
        });
      }
    });

    test('a device left out by the filters is not remembered; a new scan starts fresh', () async {
      final s = listen(central.scan(filters: const [ScanFilter(name: 'x')]));
      await pumpEventQueue();
      var id = platform.lastScanId;
      platform
        ..report(id, _result('a', localName: 'y'))
        ..report(id, _result('a', localName: 'x'));
      await pumpEventQueue();
      expect(s.results, hasLength(1));
      await s.sub.cancel();

      final again = listen(central.scan());
      await pumpEventQueue();
      id = platform.lastScanId;
      platform.report(id, _result('a', localName: 'x'));
      await pumpEventQueue();
      expect(again.results, hasLength(1), reason: 'per scan');
      await again.sub.cancel();
    });
  });

  group('throttle guard (B-SC-5)', () {
    int nativeStarts() => platform.calls.where((c) => c.startsWith('startScan')).length;

    /// Starts and cancels [n] scans now.
    void startStop(FakeAsync async, int n, [ScanOptions options = const ScanOptions()]) {
      for (var i = 0; i < n; i++) {
        final s = listen(central.scan(options: options));
        async.flushMicrotasks();
        expect(s.errors, isEmpty);
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      }
    }

    void at(FakeAsync async, Duration t) => async.elapse(t - async.elapsed);

    void run(void Function(FakeAsync async) body) => fakeAsync((async) {
      setCoreClock(async.getClock(DateTime(2026)).now);
      body(async);
      expect(async.pendingTimers, isEmpty, reason: 'no wait timer left behind');
    });

    test('wait (default 5 / 30 s): the 6th start waits, stream open and empty', () {
      run((async) {
        startStop(async, 5);
        expect(nativeStarts(), 5);
        final s = listen(central.scan());
        async.flushMicrotasks();
        at(async, const Duration(seconds: 30) - const Duration(microseconds: 1));
        expect(nativeStarts(), 5);
        expect(s.errors, isEmpty);
        expect(s.closed(), isFalse);
        bool? scanning;
        final sub = central.isScanning.listen((v) => scanning = v);
        async.flushMicrotasks();
        expect(scanning, isFalse);
        at(async, const Duration(seconds: 30));
        expect(nativeStarts(), 6, reason: 'allowed exactly when the oldest start left the window');
        expect(scanning, isTrue);
        platform.report(platform.lastScanId, _result('a'));
        async.flushMicrotasks();
        expect(s.results, hasLength(1));
        unawaited(sub.cancel());
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    test('sliding window: each start leaves it 30 s after it was made', () {
      run((async) {
        for (final t in [0, 10, 20, 25, 29]) {
          at(async, Duration(seconds: t));
          startStop(async, 1);
        }
        at(async, const Duration(seconds: 31));
        startStop(async, 1); // t=0 left the window: immediate
        expect(nativeStarts(), 6);
        final s = listen(central.scan());
        async.flushMicrotasks();
        expect(nativeStarts(), 6, reason: '10, 20, 25, 29, 31 are in the window');
        at(async, const Duration(seconds: 40) - const Duration(microseconds: 1));
        expect(nativeStarts(), 6);
        at(async, const Duration(seconds: 40));
        expect(nativeStarts(), 7);
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    test('fail: BleScanThrottled with retryAfter until a start is allowed, then close', () {
      run((async) {
        startStop(async, 5);
        at(async, const Duration(seconds: 12));
        final s = listen(
          central.scan(
            options: const ScanOptions(
              throttleGuard: ScanThrottleGuard(onExceeded: ThrottleAction.fail),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(s.errors, [
          isA<BleScanThrottled>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(seconds: 18),
          ),
        ]);
        expect(s.closed(), isTrue);
        expect(nativeStarts(), 5);
        // A refused start does not count: after retryAfter a start is allowed.
        at(async, const Duration(seconds: 30));
        startStop(async, 1);
        expect(nativeStarts(), 6);
      });
    });

    test('custom budget and window; history is shared by every scan', () {
      run((async) {
        const options = ScanOptions(
          throttleGuard: ScanThrottleGuard(maxStarts: 2, window: Duration(seconds: 1)),
        );
        startStop(async, 2, options);
        final s = listen(central.scan(options: options));
        async.flushMicrotasks();
        expect(nativeStarts(), 2);
        at(async, const Duration(seconds: 1));
        expect(nativeStarts(), 3);
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
        // The default guard (5 / 30 s) counts the starts made under the custom one.
        startStop(async, 2);
        final f = listen(
          central.scan(
            options: const ScanOptions(
              throttleGuard: ScanThrottleGuard(onExceeded: ThrottleAction.fail),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(f.errors, [
          isA<BleScanThrottled>().having(
            (e) => e.retryAfter,
            'retryAfter',
            const Duration(seconds: 29),
          ),
        ]);
        expect(nativeStarts(), 5);
      });
    });

    test('a zero window disables it', () {
      run((async) {
        startStop(
          async,
          8,
          const ScanOptions(throttleGuard: ScanThrottleGuard(window: Duration.zero)),
        );
        expect(nativeStarts(), 8);
      });
    });

    test('off on iOS (osVersion "ios …": no scan-start limit)', () {
      run((async) {
        platform.osVersion = 'ios 18.2';
        startStop(async, 7);
        expect(nativeStarts(), 7);
      });
    });

    test('waits for the maxStarts-th newest start + window, not the oldest', () {
      run((async) {
        for (var t = 0; t < 5; t++) {
          at(async, Duration(seconds: t));
          startStop(async, 1);
        }
        final s = listen(
          central.scan(options: const ScanOptions(throttleGuard: ScanThrottleGuard(maxStarts: 2))),
        );
        async.flushMicrotasks();
        expect(nativeStarts(), 5);
        at(async, const Duration(seconds: 33) - const Duration(microseconds: 1));
        expect(nativeStarts(), 5, reason: 'the 4th start (t=3 s) is still in the window');
        at(async, const Duration(seconds: 33));
        expect(nativeStarts(), 6);
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    group('platform word of osVersion (trimmed, lower case; unknown → guard on)', () {
      final cases = {
        '': true,
        'Android 34': true,
        '  android 34 ': true,
        'android-34': true,
        'ios 18.2': false,
        ' iOS 18.2': false,
        'tizen 7': true,
      };
      cases.forEach((os, guarded) {
        test('"$os" → guard ${guarded ? 'on' : 'off'}', () {
          run((async) {
            platform.osVersion = os;
            startStop(async, 5);
            final s = listen(central.scan());
            async.flushMicrotasks();
            expect(nativeStarts(), guarded ? 5 : 6);
            unawaited(s.sub.cancel());
            async.flushMicrotasks();
          });
        });
      });

      for (final (os, warns) in const [
        ('', true),
        ('android-34', true),
        ('tizen 7', true),
        ('Android 34', false),
        ('ios 18.2', false),
      ]) {
        test('"$os": ${warns ? 'one warning' : 'no warning'} over several scans', () {
          run((async) {
            final logs = <BleLogRecord>[];
            final logSub = BleAdapter.instance.logs.listen(logs.add);
            platform.osVersion = os;
            startStop(async, 3);
            async.flushMicrotasks();
            expect(
              logs.where((l) => l.level == BleLogLevel.warning && l.message.contains('osVersion')),
              hasLength(warns ? 1 : 0),
            );
            unawaited(logSub.cancel());
            async.flushMicrotasks();
          });
        });
      }
    });

    test(
      'on for Android whatever the other capabilities say (platform word, not scanModeHonoured)',
      () {
        run((async) {
          platform.caps = {'scanModeHonoured': false};
          startStop(async, 5);
          final s = listen(central.scan());
          async.flushMicrotasks();
          expect(nativeStarts(), 5, reason: 'the 6th waits');
          unawaited(s.sub.cancel());
          async.flushMicrotasks();
        });
      },
    );

    test(
      'phy le1M with extendedAdvertisingScan but no legacyOnlyScan (iOS) → BleNotSupported',
      () async {
        platform
          ..osVersion = 'ios 18.2'
          ..caps = {'legacyOnlyScan': false, 'codedPhyScan': false};
        await expectLater(
          central.scan(options: const ScanOptions(phy: ScanPhy.le1M)),
          emitsInOrder(<Object>[emitsError(isA<BleNotSupported>()), emitsDone]),
        );
        expect(platform.calls.where((x) => x.contains('Scan')), isEmpty);
      },
    );

    test('cancel while waiting: no native call, the wait timer is gone, slot free', () {
      run((async) {
        startStop(async, 5);
        final s = listen(central.scan());
        async.flushMicrotasks();
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
        expect(nativeStarts(), 5);
        expect(platform.calls.where((c) => c == 'stopScan'), hasLength(5));
        final again = listen(
          central.scan(
            options: const ScanOptions(
              throttleGuard: ScanThrottleGuard(onExceeded: ThrottleAction.fail),
            ),
          ),
        );
        async.flushMicrotasks();
        expect(again.errors, [isA<BleScanThrottled>()]);
      });
    });

    test('timeout while waiting: closes normally without a native start', () {
      run((async) {
        startStop(async, 5);
        final s = listen(central.scan(timeout: const Duration(seconds: 2)));
        async.elapse(const Duration(seconds: 2));
        expect(s.closed(), isTrue);
        expect(s.errors, isEmpty);
        expect(nativeStarts(), 5);
      });
    });

    test('power off while waiting: BlePoweredOff, no native start', () {
      run((async) {
        startStop(async, 5);
        final s = listen(central.scan());
        async.flushMicrotasks();
        platform.emit(PlatformAdapterState.poweredOff);
        async.flushMicrotasks();
        expect(s.errors, [isA<BlePoweredOff>()]);
        expect(s.closed(), isTrue);
        async.elapse(const Duration(seconds: 30));
        expect(nativeStarts(), 5);
      });
    });

    test('a failed native start counts as a start', () {
      run((async) {
        startStop(async, 4);
        platform.startError = PlatformException(
          code: 'x',
          details: PlatformErrorDetails(code: PlatformErrorCode.unknown),
        );
        final failed = listen(central.scan());
        async.flushMicrotasks();
        expect(failed.errors, hasLength(1));
        final s = listen(central.scan());
        async.flushMicrotasks();
        expect(nativeStarts(), 5, reason: 'the 6th waits');
        unawaited(s.sub.cancel());
        async.flushMicrotasks();
      });
    });

    group('invalid settings → BleInvalidArgument before any native call', () {
      final bad = {
        'maxStarts 0': const ScanThrottleGuard(maxStarts: 0),
        'negative window': const ScanThrottleGuard(window: Duration(seconds: -1)),
      };
      bad.forEach((what, guard) {
        test(what, () async {
          platform.state = PlatformAdapterState.poweredOff;
          await expectLater(
            central.scan(options: ScanOptions(throttleGuard: guard)),
            emitsInOrder(<Object>[emitsError(isA<BleInvalidArgument>()), emitsDone]),
          );
          expect(platform.calls.where((x) => x.contains('Scan')), isEmpty);
        });
      });
    });

    test('native SCAN_FAILED_SCANNING_TOO_FREQUENTLY → BleScanThrottled, close', () async {
      final s = listen(central.scan());
      await pumpEventQueue();
      platform.events.add(
        PlatformScanEvent(
          scanId: platform.lastScanId,
          error: PlatformErrorDetails(
            code: PlatformErrorCode.scanThrottled,
            nativeCode: 6,
            nativeName: 'SCAN_FAILED_SCANNING_TOO_FREQUENTLY',
          ),
        ),
      );
      await pumpEventQueue();
      expect(s.errors, [
        isA<BleScanThrottled>()
            .having((e) => e.retryAfter, 'retryAfter', Duration.zero)
            .having((e) => e.nativeCode, 'nativeCode', 6),
      ]);
      expect(s.closed(), isTrue);
      expect(await central.isScanning.first, isFalse);
    });
  });
}
