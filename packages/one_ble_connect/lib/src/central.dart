import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'adapter.dart';
import 'core/clock.dart';
import 'core/error_mapping.dart';
import 'core/guards.dart';
import 'core/logger.dart';
import 'model/capabilities.dart';
import 'model/connect.dart';
import 'model/devices.dart';
import 'model/enums.dart';
import 'model/errors.dart';
import 'model/identifiers.dart';
import 'model/scan.dart';
import 'session.dart';
import 'system_devices.dart';

/// The central role: scanning, connecting and the devices the OS knows (api.md §3).
/// `bondedDevices` lands with security (T-212b).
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
  /// [filters]: OR across filters, AND inside one; no filter = every device. They are copied when
  /// `scan()` is called, so changing them later has no effect. Every filter goes to the OS with
  /// what the bridge can express (no name: names are compared in Dart only, see [ScanFilter.name])
  /// and the core re-applies all of them, so results are the same either way (B-SC-3). A native
  /// result the core cannot map (e.g. a malformed UUID) is logged at warning and dropped (B-ER-1).
  ///
  /// Before the native start: unsupported options fail with [BleNotSupported] (B-SC-8), a malformed
  /// filter (manufacturer bytes outside 0–255, company id outside 0–0xFFFF, data without company id,
  /// mask without data or of another length, an address that is not six hex pairs separated by
  /// `:`) with [BleInvalidArgument], the radio must be on (B-AD-2: an `unknown`
  /// state is waited for up to 2 s) and, where Android needs them, location services
  /// (B-AD-6: [BlePermissionDenied] `['LOCATION_SERVICES']`). Each failure is one error, then close.
  /// When the adapter leaves `poweredOn` the scan emits [BlePoweredOff] and closes (B-AD-3), also
  /// while it is still starting. If the native scan event stream ends while the scan is open, the
  /// scan emits [BleUnknownError] and closes.
  ///
  /// Duplicates (B-SC-4): with `allowDuplicates` false the core emits a device once, then again
  /// only when its advertisement data changes (any [Advertisement] field except the PHYs; RSSI is
  /// not data) or, with `duplicateWindow`, once that long passed since it was last emitted. With a
  /// `duplicateWindow` the OS is asked for every report (iOS coalesces otherwise). A zero or
  /// negative `duplicateWindow` is a [BleInvalidArgument] (null means no window).
  ///
  /// Throttle guard (B-SC-5, D-7): on Android (the platform that limits scan starts; the core
  /// reads the platform from the bridge and keeps the guard on for an unknown one, iOS has no such
  /// limit) the core counts native scan starts,
  /// of every scan, in a sliding `throttleGuard.window`. A start that would exceed `maxStarts`
  /// waits until allowed (`wait`: the stream stays open and empty; `timeout` still counts) or fails
  /// with [BleScanThrottled] and its `retryAfter` (`fail`). A zero window turns it off;
  /// `maxStarts` below 1 or a negative window is a [BleInvalidArgument]. The OS's own
  /// `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` ends the scan with [BleScanThrottled] too
  /// (`retryAfter` zero: the OS does not say).
  Stream<ScanResult> scan({
    List<ScanFilter> filters = const [],
    ScanOptions options = const ScanOptions(),
    Duration? timeout,
  }) {
    // Copied now: later changes to the filter lists must not reach the scan.
    final matchers = [for (final f in filters) _Matcher(f)];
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
        scan = core.begin(controller, matchers, options, timeout);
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

  /// Connects, then by default requests the MTU and discovers services (D-23) before completing
  /// (B-CN-2). Waits for a usable radio first (B-AD-2).
  ///
  /// One session per device (B-CN-1): while a session for [id] is open (connecting or connected)
  /// this returns it; concurrent calls share one attempt and the first call's [options] win (the
  /// later ones are ignored and logged). A session that is disconnecting, or whose attempt was
  /// already cancelled, timed out or ended by power-off, is waited for, then a new attempt starts.
  ///
  /// The attempt, from this call until the link is up, is bounded by [ConnectOptions.timeout]
  /// whatever the reconnect policy (B-CN-3): on timeout the native attempt is cancelled and this
  /// throws [BleTimeout] (`connect`). The MTU request and the discovery are each bounded by
  /// [ConnectOptions.operationTimeout]. An MTU failure or timeout is logged, not fatal (D-23,
  /// B-Q-2); a discovery failure or timeout ([BleTimeout] `discover`) closes the link and is thrown.
  /// A link drop before this completes throws [BleConnectionFailed] with the native status in
  /// `nativeCode`. [cancelConnect] makes it throw [BleCancelled] (B-CN-4); the adapter leaving
  /// `poweredOn`, [BlePoweredOff]. After any failure the session is `closed` and not in [sessions].
  /// A zero or negative timeout of a new session is a [BleInvalidArgument].
  Future<BleSession> connect(DeviceId id, {ConnectOptions options = const ConnectOptions()}) =>
      connectSession(id, options);

  /// Aborts a pending [connect] for [id], which then throws [BleCancelled], and cancels the native
  /// attempt; completes once the session is closed. No-op (no native call) when no connect for
  /// [id] is pending (B-CN-4). A connected session is ended with [BleSession.disconnect].
  Future<void> cancelConnect(DeviceId id) => cancelSession(id);

  /// The open sessions: every session from its `connect` until it is `closed`, including one
  /// still connecting. A copy; it does not change later.
  List<BleSession> get sessions => openSessions();

  /// Devices connected to the OS by any app, this one included. iOS requires a non-empty
  /// [withServices] (empty → [BleInvalidArgument]) and lists only devices offering one of them;
  /// Android lists every connected LE device whatever [withServices] says. Not connected for this
  /// app: use [connect] with the id.
  ///
  /// Before any native call: [BleNotSupported] where `capabilities.systemConnectedDevices` is
  /// false (B-ER-2), the argument check, then the radio must be on (B-AD-2). A native failure is
  /// a [BleException] (B-ER-1).
  Future<List<BleDevice>> systemConnectedDevices({List<BleUuid> withServices = const []}) =>
      systemConnected(withServices);

  /// Devices this app has seen before (a scan, a connection, an earlier run), by id, without
  /// scanning; ids the OS does not know are left out. Waits for a usable radio first (B-AD-2).
  Future<List<BleDevice>> knownDevices(List<DeviceId> ids) => known(ids);

  /// OS connect / disconnect events of devices that offer one of [services] or have one of [ids]
  /// (D-14; iOS 13+; Android only for CDM-associated devices, where [services] is ignored: H-5).
  /// The OS matches [services]; with [ids] only, events are also filtered exactly by [ids] in Dart.
  ///
  /// Broadcast (api.md §0 rule 3): the first listen of the returned stream registers natively, the
  /// last cancel ends it (cancel does not wait for the native stop). One filter at a time
  /// (B-CN-11): calls with the same filter (the same set of [services] and the same set of [ids])
  /// share one native registration, stopped when the last of them is cancelled; a call with
  /// another filter while one is active emits [BleInvalidState] and closes, without a native call.
  ///
  /// Before any native call, each failure one error event, then close: [BleNotSupported] where
  /// `capabilities.systemConnectionEvents` is false (B-ER-2); [BleInvalidArgument] with neither
  /// [services] nor [ids]; [BleInvalidState] for another filter; the radio must be on (B-AD-2).
  /// Where native refuses (Android without a CDM association) the stream emits the
  /// [BleNotSupported] native reports, then closes; a failed native start ends every call waiting
  /// for it. When the adapter leaves `poweredOn` it emits [BlePoweredOff] and closes, like a scan
  /// (B-AD-3); the core sends the native stop best-effort. A failure of the native event stream
  /// ends every call with it. A failed native stop is logged at warning.
  Stream<SystemConnectionEvent> systemConnectionEvents({
    List<BleUuid> services = const [],
    List<DeviceId> ids = const [],
  }) => systemEvents(services, ids);
}

const String _category = 'scan';

_CentralCore _core = _CentralCore();

/// Back to a fresh central: no scan, `isScanning` false. A running scan is dropped without a
/// native call (the fake or the new isolate's `initialize` closes native scans).
@internal
void resetCentral() {
  _core.dispose();
  _core = _CentralCore();
  resetSystemEvents();
}

final class _Scan {
  _Scan(this.core, this.id, this.controller);
  final _CentralCore core;
  final int id;
  final StreamController<ScanResult> controller;
  StreamSubscription<PlatformScanEvent>? events;
  Timer? timer;
  void Function()? unregister;

  /// The throttle wait (B-SC-5), while one runs.
  Timer? _wait;
  Completer<void>? _woken;

  /// B-SC-4: per device, the data of its last emitted result and when it was emitted.
  final Map<DeviceId, ({String data, DateTime at})> _emitted = {};

  /// The native startScan call, once made.
  Future<void>? start;
  bool started = false;
  bool ended = false;
  Future<void>? done;

  /// Waits [d] on a timer that [detach] cancels (the caller re-checks [ended]).
  Future<void> sleep(Duration d) {
    final woken = _woken = Completer<void>();
    _wait = Timer(d, woken.complete);
    return woken.future;
  }

  /// Whether [r] is emitted under [o] (B-SC-4); remembers it when it is.
  bool fresh(ScanResult r, ScanOptions o) {
    if (o.allowDuplicates) return true;
    final data = _data(r.advertisement);
    final now = CoreClock.now();
    if (_emitted[r.deviceId] case final last? when last.data == data) {
      final window = o.duplicateWindow;
      if (window == null || now.difference(last.at) < window) return false;
    }
    _emitted[r.deviceId] = (data: data, at: now);
    return true;
  }

  /// Ends it locally: no more events, timeout or power-off handler.
  void detach() {
    ended = true;
    timer?.cancel();
    _wait?.cancel();
    if (_woken case final w? when !w.isCompleted) w.complete();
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

  /// Native scan start times of every scan, oldest first (B-SC-5). Only the newest `maxStarts`
  /// decide, so it keeps the newest [_keep] (the largest `maxStarts` asked for).
  final List<DateTime> _starts = [];
  int _keep = const ScanThrottleGuard().maxStarts;

  /// How long the next native start must wait under [g]; null = it may start now: fewer than
  /// `maxStarts` starts in the sliding window, i.e. the `maxStarts`-th newest left it.
  Duration? _throttled(ScanThrottleGuard g) {
    if (g.maxStarts > _keep) _keep = g.maxStarts;
    if (_starts.length < g.maxStarts) return null;
    final wait = _starts[_starts.length - g.maxStarts].add(g.window).difference(CoreClock.now());
    return wait > Duration.zero ? wait : null;
  }

  void _started() {
    _starts.add(CoreClock.now());
    if (_starts.length > _keep) _starts.removeRange(0, _starts.length - _keep);
  }

  bool _warnedPlatform = false;

  /// Whether the platform limits scan starts (B-SC-5). Fail safe: on unless the platform word of
  /// `osVersion` is a known platform without that limit ("ios"; "macos" joins in Stage 2). An
  /// unknown or empty word is logged at warning once.
  bool _limitsScanStarts(BleCapabilities caps) {
    final word = platformOf(caps);
    if (word == 'ios') return false;
    if (word != 'android' && !_warnedPlatform) {
      _warnedPlatform = true;
      coreLogger.log(
        BleLogLevel.warning,
        _category,
        () => 'unknown platform "$word" in osVersion: the scan throttle guard stays on',
      );
    }
    return true;
  }

  void _setScanning(bool v) {
    if (_disposed || v == scanning) return;
    scanning = v;
    changes.add(v);
  }

  _Scan begin(
    StreamController<ScanResult> controller,
    List<_Matcher> matchers,
    ScanOptions options,
    Duration? timeout,
  ) {
    final s = active = _Scan(this, ++_nextId, controller);
    if (timeout != null) {
      s.timer = Timer(timeout, () => unawaited(end(s, stopNative: true)));
    }
    unawaited(_start(s, matchers, options));
    return s;
  }

  Future<void> _start(_Scan s, List<_Matcher> matchers, ScanOptions options) async {
    // Registered first, so a power-off while the scan is still starting (the radio, location or the
    // earlier stop) ends it too (B-AD-3); the OS has no scan of ours to stop.
    s.unregister = onPowerOff(
      () => unawaited(end(s, error: const BlePoweredOff(message: 'Bluetooth turned off'))),
    );
    try {
      final p = await corePlatform();
      final caps = await BleAdapter.instance.capabilities();
      _check(caps, matchers, options);
      await requireRadio();
      await requireLocationServices();
      if (stopped case final f?) await f;
      if (s.ended) return;
      // B-SC-5: Android only, the platform that limits scan starts (see scan()).
      final guard = options.throttleGuard;
      final limited = _limitsScanStarts(caps);
      while (limited) {
        final wait = _throttled(guard);
        if (wait == null) break;
        if (guard.onExceeded == ThrottleAction.fail) throw BleScanThrottled(retryAfter: wait);
        coreLogger.log(BleLogLevel.info, _category, () => 'scan #${s.id} throttled: waits $wait');
        await s.sleep(wait);
        if (s.ended) return;
      }
      coreLogger.log(BleLogLevel.debug, _category, () => 'startScan #${s.id}');
      s.events = p.scanEvents.listen(
        (e) {
          if (e.scanId != s.id || s.ended) return; // a late event of an earlier scan
          if (e.error case final error?) {
            unawaited(end(s, error: _scanError(error)));
          } else if (e.result case final r?) {
            final ScanResult result;
            try {
              result = scanResultFromPlatform(r, rawBytes: caps.rawAdvertisementBytes);
            } catch (error) {
              // One bad report must not end the scan or escape as an unhandled error (B-ER-1).
              coreLogger.log(
                BleLogLevel.warning,
                _category,
                () => 'scan #${s.id}: dropped a malformed result from ${r.deviceId}',
                error: error,
              );
              return;
            }
            if ((matchers.isEmpty || matchers.any((m) => m.matches(result))) &&
                s.fresh(result, options)) {
              s.controller.add(result);
            }
          }
        },
        onError: (Object e) => unawaited(end(s, error: _scanError(e), stopNative: true)),
        onDone: () => unawaited(
          end(
            s,
            error: const BleUnknownError(message: 'The native scan event stream ended'),
            stopNative: true,
          ),
        ),
      );
      _started();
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
void _check(BleCapabilities caps, List<_Matcher> filters, ScanOptions options) {
  requireSupported(caps.scan, 'scan');
  if (options.legacyOnly) requireSupported(caps.legacyOnlyScan, 'ScanOptions.legacyOnly');
  switch (options.phy) {
    case ScanPhy.all:
      break;
    case ScanPhy.le1M:
      // PHY selection: Android 26+ (setPhy / setLegacy, the same API as legacyOnly); iOS cannot
      // choose a PHY, even though it scans extended advertising.
      requireSupported(caps.legacyOnlyScan, 'ScanOptions.phy le1M');
    case ScanPhy.leCoded:
      requireSupported(caps.codedPhyScan, 'ScanOptions.phy leCoded');
  }
  if (options.duplicateWindow case final w? when w <= Duration.zero) {
    throw BleInvalidArgument(
      message: 'ScanOptions.duplicateWindow must be positive (null = no window), got $w',
    );
  }
  final guard = options.throttleGuard;
  if (guard.maxStarts < 1 || guard.window.isNegative) {
    throw BleInvalidArgument(
      message:
          'ScanThrottleGuard needs maxStarts >= 1 and a window >= 0 '
          '(got ${guard.maxStarts}, ${guard.window})',
    );
  }
  for (final f in filters) {
    if (f.address != null) requireSupported(caps.scanFilterAddress, 'ScanFilter.address');
    final data = f.manufacturerData;
    final mask = f.mask;
    if (f.address case final a? when !_address.hasMatch(a)) {
      throw BleInvalidArgument(
        message: 'ScanFilter.address "$a" is not six hex pairs separated by ":"',
      );
    }
    if (f.manufacturerId case final id? when id < 0 || id > 0xffff) {
      throw BleInvalidArgument(message: 'ScanFilter.manufacturerId $id is outside 0–0xFFFF');
    }
    if ([...?data, ...?mask].any(_notByte)) {
      throw const BleInvalidArgument(
        message: 'ScanFilter.manufacturerData / manufacturerDataMask bytes must be 0–255',
      );
    }
    if (f.serviceData.values.any((v) => v != null && v.any(_notByte))) {
      throw const BleInvalidArgument(message: 'ScanFilter.serviceData bytes must be 0–255');
    }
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

bool _notByte(int b) => b < 0 || b > 0xff;

final RegExp _address = RegExp(r'^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$');

BleException _scanError(Object e) => toBleException(e, const ErrorContext(operation: 'scan'));

PlatformScanSettings _settings(ScanOptions o) => PlatformScanSettings(
  mode: PlatformScanMode.values.byName(o.mode.name),
  // With a window the core must see every report to re-emit after it (B-SC-4).
  allowDuplicates: o.allowDuplicates || o.duplicateWindow != null,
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
      manufacturerData = _copy(f.manufacturerData),
      mask = _copy(f.manufacturerDataMask),
      serviceData = {for (final MapEntry(:key, :value) in f.serviceData.entries) key: _copy(value)},
      deviceIds = Set.of(f.deviceIds),
      address = f.address?.toUpperCase();

  final List<BleUuid> services;
  final String? name;
  final String? namePrefix;
  final int? manufacturerId;

  /// Not yet [Uint8List]: [_check] rejects values outside 0–255 instead of truncating them.
  final List<int>? manufacturerData;
  final List<int>? mask;
  final Map<BleUuid, List<int>?> serviceData;
  final Set<DeviceId> deviceIds;

  /// Upper case, as Android expects it natively.
  final String? address;

  /// What the bridge can express: no name prefix or device ids, one service data entry (the
  /// first). Native results are a superset; [matches] narrows them.
  ///
  /// [name] is not sent: [ScanResult.name] is the local name, else the OS-cached name, and a
  /// native name filter (Android `setDeviceName`) may compare only one of them, which could drop
  /// a device the Dart check passes (B-SC-3). Names are filtered in Dart only.
  PlatformScanFilter get native {
    final sd = serviceData.entries.firstOrNull;
    return PlatformScanFilter(
      serviceUuids: [for (final u in services) u.value],
      manufacturerId: manufacturerId,
      manufacturerData: _bytes(manufacturerData),
      manufacturerDataMask: _bytes(mask),
      serviceDataUuid: sd?.key.value,
      serviceData: _bytes(sd?.value),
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

/// The advertisement data compared for duplicates (B-SC-4): every field but the PHYs, map entries
/// in key order.
String _data(Advertisement a) => jsonEncode([
  a.localName,
  [for (final u in a.serviceUuids) u.value],
  [for (final u in a.solicitedServiceUuids) u.value],
  [
    for (final k in a.manufacturerData.keys.toList()..sort()) [k, a.manufacturerData[k]],
  ],
  [
    for (final k in a.serviceData.keys.toList()..sort()) [k.value, a.serviceData[k]],
  ],
  a.txPowerLevel,
  a.connectable,
  a.rawBytes,
]);

Uint8List? _bytes(List<int>? b) => b == null ? null : Uint8List.fromList(b);

List<int>? _copy(List<int>? b) => b == null ? null : List.unmodifiable(b);

/// [data] starts with [prefix] (null = anything), bits compared under [mask] when set.
bool _startsWith(Uint8List data, List<int>? prefix, List<int>? mask) {
  if (prefix == null) return true;
  if (data.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    final m = mask?[i] ?? 0xff;
    if (data[i] & m != prefix[i] & m) return false;
  }
  return true;
}
