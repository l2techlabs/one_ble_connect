import 'dart:async';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'adapter.dart';
import 'core/error_mapping.dart';
import 'core/guards.dart';
import 'core/logger.dart';
import 'model/capabilities.dart';
import 'model/enums.dart';
import 'model/errors.dart';
import 'model/identifiers.dart';
import 'model/scan.dart';

/// The central role: scanning (api.md §3). `connect`, `sessions` and the system-device calls land
/// with T-206a and later tasks.
final class BleCentral {
  BleCentral._();

  static final BleCentral _instance = BleCentral._();

  /// The one central.
  static BleCentral get instance => _instance;

  /// Scans while listened to. Single-subscription. One scan per app (D-18): listening while
  /// another scan runs emits [BleScanInProgress] as the only event and closes (B-SC-1).
  /// Cancelling the subscription stops the native scan; the returned future completes when it
  /// stopped, and the next scan starts only after that. Closes normally at [timeout] (counted from
  /// the listen; B-SC-2).
  ///
  /// [filters]: OR across filters, AND inside one; no filter = every device. Every filter goes to
  /// the OS and the core re-applies all of them, so results are the same either way (B-SC-3).
  ///
  /// Before the native start: unsupported options fail with [BleNotSupported] (B-SC-8), a malformed
  /// manufacturer filter with [BleInvalidArgument], the radio must be on (B-AD-2: an `unknown`
  /// state is waited for up to 2 s) and, where Android needs them, location services
  /// (B-AD-6: [BlePermissionDenied] `['LOCATION_SERVICES']`). Each failure is one error, then close.
  /// When the adapter leaves `poweredOn` the scan emits [BlePoweredOff] and closes (B-AD-3).
  ///
  /// `allowDuplicates`, `duplicateWindow` and `throttleGuard` are passed on but not yet enforced by
  /// the core (T-205b).
  Stream<ScanResult> scan({
    List<ScanFilter> filters = const [],
    ScanOptions options = const ScanOptions(),
    Duration? timeout,
  }) {
    _Scan? scan;
    late final StreamController<ScanResult> controller;
    controller = StreamController<ScanResult>(
      onListen: () {
        final core = _core;
        if (core.active != null) {
          controller.addError(const BleScanInProgress());
          unawaited(controller.close());
          return;
        }
        scan = core.begin(controller, filters, options, timeout);
      },
      onCancel: () => scan?.core.end(scan!, stopNative: true),
    );
    return controller.stream;
  }

  /// Whether a native scan runs: the current value first to each listener, then every change,
  /// without repeats. Broadcast. `true` once the OS accepted the start, `false` once it stopped.
  Stream<bool> get isScanning {
    final core = _core;
    return Stream.multi((controller) {
      bool? last;
      void emit(bool v) {
        if (v == last) return;
        last = v;
        controller.add(v);
      }

      final sub = core.changes.stream.listen(emit, onDone: controller.close);
      controller.onCancel = sub.cancel;
      emit(core.scanning);
    }, isBroadcast: true);
  }
}

const String _category = 'scan';

_CentralCore _core = _CentralCore();

/// Back to a fresh central: no scan, `isScanning` false. A running scan is dropped without a
/// native call (the fake or the new isolate's `initialize` closes native scans).
@internal
void resetCentral() {
  _core.dispose();
  _core = _CentralCore();
}

final class _Scan {
  _Scan(this.core, this.id, this.controller);
  final _CentralCore core;
  final int id;
  final StreamController<ScanResult> controller;
  StreamSubscription<PlatformScanEvent>? events;
  Timer? timer;
  void Function()? unregister;

  /// The native startScan call, once made.
  Future<void>? start;
  bool started = false;
  bool ended = false;
  Future<void>? done;

  /// Ends it locally: no more events, timeout or power-off handler.
  void detach() {
    ended = true;
    timer?.cancel();
    unregister?.call();
    unawaited(events?.cancel());
  }
}

final class _CentralCore {
  final StreamController<bool> changes = StreamController.broadcast(sync: true);
  bool scanning = false;
  int _nextId = 0;
  _Scan? active;

  /// Completes when every native stop asked for so far completed (B-SC-1). Null until the first
  /// end, so no future is created outside the zone of the scan that uses it (fake time).
  Future<void>? stopped;
  bool _disposed = false;

  void _setScanning(bool v) {
    if (_disposed || v == scanning) return;
    scanning = v;
    changes.add(v);
  }

  _Scan begin(
    StreamController<ScanResult> controller,
    List<ScanFilter> filters,
    ScanOptions options,
    Duration? timeout,
  ) {
    final s = active = _Scan(this, ++_nextId, controller);
    if (timeout != null) {
      s.timer = Timer(timeout, () => unawaited(end(s, stopNative: true)));
    }
    unawaited(_start(s, filters, options));
    return s;
  }

  Future<void> _start(_Scan s, List<ScanFilter> filters, ScanOptions options) async {
    try {
      final p = await corePlatform();
      final caps = await BleAdapter.instance.capabilities();
      _check(caps, filters, options);
      final matchers = [for (final f in filters) _Matcher(f)];
      await requireRadio();
      await requireLocationServices();
      if (stopped case final f?) await f;
      if (s.ended) return;
      coreLogger.log(BleLogLevel.debug, _category, () => 'startScan #${s.id}');
      s.events = p.scanEvents.listen((e) {
        if (e.scanId != s.id || s.ended) return; // a late event of an earlier scan
        if (e.error case final error?) {
          unawaited(end(s, error: _scanError(error)));
        } else if (e.result case final r?) {
          final result = scanResultFromPlatform(r, rawBytes: caps.rawAdvertisementBytes);
          if (matchers.isEmpty || matchers.any((m) => m.matches(result))) {
            s.controller.add(result);
          }
        }
      }, onError: (Object e) => unawaited(end(s, error: _scanError(e), stopNative: true)));
      // The OS stopped the scan itself; no native stop (B-AD-3).
      s.unregister = onPowerOff(
        () => unawaited(end(s, error: const BlePoweredOff(message: 'Bluetooth turned off'))),
      );
      final start = s.start = p.startScan(s.id, [
        for (final m in matchers) m.native,
      ], _settings(options));
      await start;
      if (s.ended) return;
      s.started = true;
      _setScanning(true);
    } catch (e) {
      if (s.start != null && s.ended) return; // the start failed after a cancel: nothing to stop
      await end(s, error: toBleException(e, const ErrorContext(operation: 'startScan')));
    }
  }

  /// Ends [s] once: an [error] is its last event before the close. [stopNative] (cancel, timeout)
  /// stops the native scan after a pending start; the returned future completes when it stopped.
  Future<void> end(_Scan s, {BleException? error, bool stopNative = false}) {
    if (s.done case final d?) return d;
    s.detach();
    if (identical(active, s)) active = null;
    final stop = stopNative && !_disposed ? _stopNative(s) : Future<void>.value();
    final previous = stopped;
    final all = stopped = previous == null ? stop : Future.wait([previous, stop]).then((_) {});
    return s.done = all.then((_) {
      if (active?.started != true) _setScanning(false);
      if (error != null) {
        coreLogger.log(BleLogLevel.warning, _category, () => 'scan #${s.id} failed', error: error);
        s.controller.addError(error);
      }
      unawaited(s.controller.close());
    });
  }

  Future<void> _stopNative(_Scan s) async {
    final start = s.start;
    if (start == null) return; // never reached the OS
    try {
      await start;
    } catch (_) {
      return; // the OS did not start it
    }
    try {
      coreLogger.log(BleLogLevel.debug, _category, () => 'stopScan #${s.id}');
      await (await corePlatform()).stopScan();
    } catch (e) {
      coreLogger.log(
        BleLogLevel.warning,
        _category,
        () => 'stopScan failed',
        error: toBleException(e, const ErrorContext(operation: 'stopScan')),
      );
    }
  }

  void dispose() {
    _disposed = true;
    active?.detach();
    unawaited(changes.close());
  }
}

/// Unsupported options (B-SC-8, B-ER-2) and malformed filters, before any native scan call.
void _check(BleCapabilities caps, List<ScanFilter> filters, ScanOptions options) {
  requireSupported(caps.scan, 'scan');
  if (options.legacyOnly) requireSupported(caps.legacyOnlyScan, 'ScanOptions.legacyOnly');
  switch (options.phy) {
    case ScanPhy.all:
      break;
    case ScanPhy.le1M:
      // Android: setPhy needs extended (non-legacy) scanning, API 26.
      requireSupported(caps.extendedAdvertisingScan, 'ScanOptions.phy le1M');
    case ScanPhy.leCoded:
      requireSupported(caps.codedPhyScan, 'ScanOptions.phy leCoded');
  }
  for (final f in filters) {
    if (f.address != null) requireSupported(caps.scanFilterAddress, 'ScanFilter.address');
    final data = f.manufacturerData;
    final mask = f.manufacturerDataMask;
    if (data != null && f.manufacturerId == null) {
      throw const BleInvalidArgument(message: 'ScanFilter.manufacturerData needs manufacturerId');
    }
    if (mask != null && (data == null || mask.length != data.length)) {
      throw const BleInvalidArgument(
        message: 'ScanFilter.manufacturerDataMask needs manufacturerData of the same length',
      );
    }
  }
}

BleException _scanError(Object e) => toBleException(e, const ErrorContext(operation: 'scan'));

PlatformScanSettings _settings(ScanOptions o) => PlatformScanSettings(
  mode: PlatformScanMode.values.byName(o.mode.name),
  allowDuplicates: o.allowDuplicates,
  legacyOnly: o.legacyOnly,
  phy: PlatformScanPhy.values.byName(o.phy.name),
);

/// One filter, copied at scan start: its native form and its Dart check (B-SC-3).
final class _Matcher {
  _Matcher(ScanFilter f)
    : services = List.of(f.services),
      name = f.name,
      namePrefix = f.namePrefix,
      manufacturerId = f.manufacturerId,
      manufacturerData = _bytes(f.manufacturerData),
      mask = _bytes(f.manufacturerDataMask),
      serviceData = {
        for (final MapEntry(:key, :value) in f.serviceData.entries) key: _bytes(value),
      },
      deviceIds = Set.of(f.deviceIds),
      address = f.address?.toUpperCase();

  final List<BleUuid> services;
  final String? name;
  final String? namePrefix;
  final int? manufacturerId;
  final Uint8List? manufacturerData;
  final Uint8List? mask;
  final Map<BleUuid, Uint8List?> serviceData;
  final Set<DeviceId> deviceIds;

  /// Upper case, as Android expects it natively.
  final String? address;

  /// What the bridge can express: no name prefix or device ids, one service data entry (the
  /// first). Native results are a superset; [matches] narrows them.
  PlatformScanFilter get native {
    final sd = serviceData.entries.firstOrNull;
    return PlatformScanFilter(
      serviceUuids: [for (final u in services) u.value],
      name: name,
      manufacturerId: manufacturerId,
      manufacturerData: manufacturerData,
      manufacturerDataMask: mask,
      serviceDataUuid: sd?.key.value,
      serviceData: sd?.value,
      address: address,
    );
  }

  /// Every condition. [address] is compared with the device id, which on Android (the only
  /// platform with `scanFilterAddress`) is the public address; case-insensitive.
  bool matches(ScanResult r) {
    if (address case final x? when r.deviceId.value.toUpperCase() != x) return false;
    final a = r.advertisement;
    if (!services.every(a.serviceUuids.contains)) return false;
    if (name != null && r.name != name) return false;
    if (namePrefix case final p? when !(r.name?.startsWith(p) ?? false)) return false;
    if (deviceIds.isNotEmpty && !deviceIds.contains(r.deviceId)) return false;
    if (manufacturerId case final id?) {
      final payload = a.manufacturerData[id];
      if (payload == null || !_startsWith(payload, manufacturerData, mask)) return false;
    }
    for (final MapEntry(:key, :value) in serviceData.entries) {
      final data = a.serviceData[key];
      if (data == null || !_startsWith(data, value, null)) return false;
    }
    return true;
  }
}

Uint8List? _bytes(List<int>? b) => b == null ? null : Uint8List.fromList(b);

/// [data] starts with [prefix] (null = anything), bits compared under [mask] when set.
bool _startsWith(Uint8List data, Uint8List? prefix, Uint8List? mask) {
  if (prefix == null) return true;
  if (data.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    final m = mask?[i] ?? 0xff;
    if (data[i] & m != prefix[i] & m) return false;
  }
  return true;
}
