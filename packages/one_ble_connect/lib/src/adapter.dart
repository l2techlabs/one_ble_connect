import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'core/clock.dart';
import 'core/error_mapping.dart';
import 'core/guards.dart';
import 'core/logger.dart';
import 'model/capabilities.dart';
import 'model/enums.dart';
import 'model/errors.dart';
import 'model/identifiers.dart';
import 'model/log_record.dart';
import 'model/permissions.dart';

/// The Bluetooth radio: its state, permissions, what it can do, the system screens and the logs
/// (api.md §2).
///
/// If the app is misconfigured (missing manifest permission or Info.plist key, Android target SDK
/// below 31), [prepare] returns [BleReadiness.misconfigured] and every other call, including
/// [checkPermissions] and [requestPermissions], throws [BleMisconfigured] (B-AD-4).
final class BleAdapter {
  BleAdapter._();

  static final BleAdapter _instance = BleAdapter._();

  /// The one adapter.
  static BleAdapter get instance => _instance;

  /// The radio state: the current state first to each listener, then every change, without
  /// repeats (B-AD-1). Broadcast. iOS `resetting` is reported as `unknown`.
  ///
  /// If initialization fails, each listener waiting for its first state gets that error once
  /// and stays subscribed; the next listener (or any other call) retries initialization.
  Stream<AdapterState> get states {
    final core = _core;
    return Stream.multi((controller) {
      AdapterState? last;
      void emit(AdapterState s) {
        if (s == last) return;
        last = s;
        controller.add(s);
      }

      final sub = core.changes.stream.listen(emit, onDone: controller.close);
      controller.onCancel = sub.cancel;
      if (core.state case final s?) {
        emit(s);
      } else {
        unawaited(
          core.ready().then<void>(
            (_) {
              if (core.state case final s?) emit(s);
            },
            onError: (Object e, StackTrace st) {
              if (!controller.isClosed) controller.addError(e, st);
            },
          ),
        );
      }
    }, isBroadcast: true);
  }

  /// The current radio state, without waiting for a change.
  Future<AdapterState> get state async {
    final core = _core;
    await core.ready();
    return core.state ?? AdapterState.unknown;
  }

  /// Computed once; refreshed each time the adapter reaches poweredOn (B-LC-4).
  Future<BleCapabilities> capabilities() => _core.capabilities();

  /// The permissions [roles] need, without showing UI and without creating an iOS manager
  /// (B-LC-2). On Android it includes ACCESS_FINE_LOCATION when the last [requestPermissions] or
  /// [prepare] passed `scanForLocation: true`.
  Future<BlePermissionStatus> checkPermissions({Set<BleRole> roles = const {BleRole.central}}) {
    final core = _core;
    return core.permissions(roles, core.scanForLocation, request: false);
  }

  /// Android: the runtime permission dialog. iOS: creates the manager, which shows the one-time
  /// system prompt, and waits for the answer (B-AD-5). [scanForLocation] (Android, D-2): the app
  /// derives location from scans, so ACCESS_FINE_LOCATION and location services are needed too.
  Future<BlePermissionStatus> requestPermissions({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false,
  }) {
    final core = _core..scanForLocation = scanForLocation;
    return core.permissions(roles, scanForLocation, request: true);
  }

  /// Check → request (only when a permission can still be granted) → radio state (B-AD-4).
  /// Never throws for these expected states; permissions are reported before the radio, the
  /// radio before location services. A state still `unknown` is waited for up to 2 s (B-AD-2).
  Future<BleReadiness> prepare({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false,
  }) async {
    final core = _core..scanForLocation = scanForLocation;
    coreLogger.log(
      BleLogLevel.debug,
      _category,
      () => 'prepare(${roles.map((r) => r.name)}, scanForLocation: $scanForLocation)',
    );
    BlePermissionStatus status;
    try {
      status = await core.permissions(roles, scanForLocation, request: false);
      if (status.overall == BleReadiness.permissionDenied) {
        status = await core.permissions(roles, scanForLocation, request: true);
      }
    } on BleMisconfigured {
      return BleReadiness.misconfigured;
    }
    if (status.overall != BleReadiness.ready &&
        status.overall != BleReadiness.locationServicesOff) {
      return status.overall;
    }
    await core.knownState(roles: roles);
    return switch (core.state) {
      AdapterState.poweredOn => status.overall,
      AdapterState.unsupported => BleReadiness.unsupported,
      AdapterState.unauthorized => BleReadiness.permissionDenied,
      _ => BleReadiness.poweredOff,
    };
  }

  /// Android: system "turn on Bluetooth" dialog; true if on afterwards.
  /// iOS: [BleNotSupported], before any native call of that operation (B-ER-2).
  /// There is no enable()/disable().
  Future<bool> requestEnable() async {
    final core = _core;
    requireSupported((await core.capabilities()).requestEnable, 'requestEnable');
    coreLogger.log(BleLogLevel.debug, _category, () => 'requestEnable()');
    return core.call('requestEnable', (p) => p.requestEnable());
  }

  /// Opens a system settings screen. [BleSettingsPage.location] opens the app page outside
  /// Android (hint H-5).
  Future<void> openSettings({BleSettingsPage page = BleSettingsPage.bluetooth}) {
    coreLogger.log(BleLogLevel.debug, _category, () => 'openSettings(${page.name})');
    return _core.call(
      'openSettings',
      (p) => p.openSettings(PlatformSettingsPage.values.byName(page.name)),
    );
  }

  /// Log records at or above [logLevel], from the core and the native side (category
  /// "native.android" / "native.ios"). Nothing leaves the device.
  Stream<BleLogRecord> get logs => coreLogger.records;

  /// Minimum level of [logs]; default warning, `off` emits nothing (B-LG-1).
  BleLogLevel get logLevel => coreLogger.level;

  /// Sets the level; native logging follows it.
  set logLevel(BleLogLevel level) {
    coreLogger.level = level;
    _core.pushLogLevel();
  }
}

const String _category = 'adapter';

/// When native reports `misconfigured` without a fix text.
const String _defaultFix =
    'Bluetooth is not configured for this app: check the manifest permissions, the Info.plist '
    'usage description (NSBluetoothAlwaysUsageDescription) and an Android target SDK of 31+';

/// How long an operation that needs the radio waits for `unknown` to resolve (B-AD-2).
const Duration _unknownWait = Duration(seconds: 2);

_AdapterCore _core = _AdapterCore();

/// The platform, initialized once before its first use (ble_api.dart `initialize`, B-LC-3).
/// Initializing creates nothing that prompts. Every core area reaches the platform through it.
@internal
Future<BlePlatform> corePlatform() => _core.ready();

/// Waits for a usable radio (B-AD-2): while the state is `unknown` it waits up to 2 s for a
/// definite one; then anything but `poweredOn` fails: [BlePermissionDenied] when `unauthorized`,
/// else [BlePoweredOff].
@internal
Future<void> requireRadio() => _core.requireRadio();

/// For `scan()` (B-AD-6): checks the central permissions with the `scanForLocation` of the last
/// `requestPermissions`/`prepare` and throws `BlePermissionDenied(['LOCATION_SERVICES'])` when
/// Android reports location services off (Android 24–30, or 31+ with `scanForLocation`). Android
/// returns no results instead of failing the scan, so the core fails it. Other permission results
/// are left to the native call.
@internal
Future<void> requireLocationServices() async {
  final core = _core;
  final s = await core.permissions(const {BleRole.central}, core.scanForLocation, request: false);
  if (s.overall == BleReadiness.locationServicesOff) {
    throw const BlePermissionDenied(
      permissions: ['LOCATION_SERVICES'],
      message: 'Location services are off; Android returns no scan results without them',
    );
  }
}

/// Registers [handler] to run synchronously each time the adapter leaves `poweredOn` (B-AD-3),
/// after the new state is set and before listeners of `states` hear it. Handlers run in
/// registration order; one that throws is logged and does not stop the others. Returns a function
/// that unregisters it. `resetCore` drops every handler.
@internal
void Function() onPowerOff(void Function() handler) {
  final core = _core;
  final entry = _Handler(handler);
  core.powerOff.add(entry);
  return () => core.powerOff.remove(entry);
}

/// Back to a fresh adapter: not initialized, no state, no capabilities, no handlers.
@internal
void resetAdapter() {
  _core.dispose();
  _core = _AdapterCore();
}

final class _Handler {
  _Handler(this.run);
  final void Function() run;
}

final class _AdapterCore {
  /// Sync, so each state reaches the `states` forwarders in order, before anything later.
  final StreamController<AdapterState> changes = StreamController.broadcast(sync: true);
  final List<_Handler> powerOff = [];
  AdapterState? state;
  Future<BlePlatform>? _ready;
  BlePlatform? _platform;
  Future<BleCapabilities>? _capabilities;
  StreamSubscription<PlatformAdapterState>? _statesSub;
  StreamSubscription<PlatformLogRecord>? _logsSub;
  bool _disposed = false;

  /// The `scanForLocation` of the last requestPermissions / prepare (B-AD-6, D-2).
  bool scanForLocation = false;

  /// Initializes once; a misconfigured app fails with [BleMisconfigured] (B-AD-4). The future is
  /// stored before anything runs, so a synchronous throw from
  /// the platform cannot leave a failed future cached; a failure clears it for the next use.
  Future<BlePlatform> ready() {
    if (_ready case final r?) return r;
    final done = Completer<BlePlatform>();
    final r = _ready = done.future;
    unawaited(
      _start().then(
        done.complete,
        onError: (Object e, StackTrace st) {
          if (identical(_ready, r)) _ready = null;
          done.completeError(e, st);
        },
      ),
    );
    return r;
  }

  Future<BlePlatform> _start() async {
    final p = BlePlatform.instance;
    try {
      await p.initialize();
      // Before any OS call; never shows UI or creates a manager. Not cached on failure, so each
      // use checks again.
      final check = await p.checkPermissions(const [PlatformRole.central], scanForLocation);
      if (check.overall == PlatformReadiness.misconfigured) {
        throw BleMisconfigured(fix: check.misconfiguration ?? _defaultFix);
      }
      if (_disposed) return p;
      _platform = p;
      pushLogLevel();
      // The native log channel ending (engine detach) stops forwarding only.
      _logsSub = p.nativeLogs.listen(
        _nativeLog,
        onError: (Object e) => coreLogger.log(
          BleLogLevel.warning,
          _category,
          () => 'native log stream failed',
          error: e,
        ),
      );
      _statesSub = p.adapterStates.listen(
        (s) => _set(AdapterState.values.byName(s.name)),
        onError: (Object e) => coreLogger.log(
          BleLogLevel.warning,
          _category,
          () => 'adapter state stream failed',
          error: e,
        ),
      );
      final s = await p.getAdapterState();
      if (state == null) _set(AdapterState.values.byName(s.name)); // else an event is newer
      return p;
    } catch (e) {
      _platform = null;
      unawaited(_cancelSubscriptions());
      throw toBleException(e, const ErrorContext(operation: 'initialize'));
    }
  }

  void _set(AdapterState s) {
    if (_disposed || s == state) return;
    final previous = state;
    state = s;
    coreLogger.log(BleLogLevel.info, _category, () => 'state ${previous?.name} → ${s.name}');
    // Reaching poweredOn (not the first known state): recomputed on next use (B-LC-4).
    if (s == AdapterState.poweredOn && previous != null) _capabilities = null;
    if (previous == AdapterState.poweredOn) {
      for (final h in [...powerOff]) {
        try {
          h.run();
        } catch (e) {
          coreLogger.log(BleLogLevel.error, _category, () => 'power-off handler failed', error: e);
        }
      }
    }
    changes.add(s);
  }

  Future<BleCapabilities> capabilities() {
    if (_capabilities case final c?) return c;
    final c = _capabilities = call('getCapabilities', (p) async {
      return capabilitiesFromPlatform(await p.getCapabilities());
    });
    // A failure is not cached; the caller still gets the error from [c].
    unawaited(
      c.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_capabilities, c)) _capabilities = null;
        },
      ),
    );
    return c;
  }

  /// check/requestPermissions, after initialization (a misconfiguration throws, B-AD-4).
  Future<BlePermissionStatus> permissions(
    Set<BleRole> roles,
    bool scanForLocation, {
    required bool request,
  }) async {
    final p = await ready();
    final platformRoles = [
      for (final r in BleRole.values)
        if (roles.contains(r)) PlatformRole.values.byName(r.name),
    ];
    final operation = request ? 'requestPermissions' : 'checkPermissions';
    coreLogger.log(BleLogLevel.debug, _category, () => '$operation(${roles.map((r) => r.name)})');
    final status = await _mapped(
      operation,
      () => request
          ? p.requestPermissions(platformRoles, scanForLocation)
          : p.checkPermissions(platformRoles, scanForLocation),
    );
    // A misconfiguration can also show up after a successful start (another role, or
    // scanForLocation without the manifest override); it throws like everywhere else (B-AD-4).
    if (status.overall == PlatformReadiness.misconfigured) {
      throw BleMisconfigured(fix: status.misconfiguration ?? _defaultFix);
    }
    return permissionStatusFromPlatform(status);
  }

  /// Runs a platform call after initialization; errors become [BleException]s and are logged.
  Future<T> call<T>(String operation, Future<T> Function(BlePlatform p) body) async {
    final p = await ready();
    return _mapped(operation, () => body(p));
  }

  Future<T> _mapped<T>(String operation, Future<T> Function() body) async {
    try {
      return await body();
    } catch (e) {
      final error = toBleException(e, ErrorContext(operation: operation));
      coreLogger.log(BleLogLevel.warning, _category, () => '$operation failed', error: error);
      throw error;
    }
  }

  Future<void> requireRadio() async {
    await ready();
    await knownState();
    switch (state) {
      case AdapterState.poweredOn:
        return;
      case AdapterState.unauthorized:
        throw const BlePermissionDenied(message: 'Bluetooth is not authorized for this app');
      case final s:
        throw BlePoweredOff(message: 'Bluetooth is ${s?.name ?? AdapterState.unknown.name}');
    }
  }

  /// While the state is `unknown`, asks for Bluetooth once (central role) and then waits up to 2 s
  /// for a definite state (B-AD-2). On iOS the state only exists once a manager exists; asking is the
  /// first use that creates it (B-LC-2, ios.md §2.1) — it prompts only if the app never asked
  /// before. Android with permissions granted shows nothing. If a prompt appears, the 2 s wait
  /// starts after the user answers (B-AD-5). Android normally reports a definite state, so the
  /// request there is rare; if it happens with permissions missing, the system dialog shows.
  Future<void> knownState({Set<BleRole> roles = const {BleRole.central}}) async {
    if (state == AdapterState.unknown) {
      await permissions(roles, scanForLocation, request: true);
    }
    if (state == AdapterState.unknown) {
      final known = Completer<void>();
      final sub = changes.stream.listen((s) {
        if (s != AdapterState.unknown && !known.isCompleted) known.complete();
      });
      try {
        await withTimeout(known.future, _unknownWait, () => const BlePoweredOff());
      } on BlePoweredOff {
        // Still unknown after the wait: reported below.
      } finally {
        unawaited(sub.cancel());
      }
    }
  }

  void pushLogLevel() {
    final p = _platform;
    if (p == null) return;
    final level = coreLogger.level;
    unawaited(
      p.setNativeLogLevel(level.index).catchError((Object e) {
        coreLogger.log(BleLogLevel.warning, _category, () => 'setNativeLogLevel failed', error: e);
      }),
    );
  }

  void _nativeLog(PlatformLogRecord r) {
    final category = defaultTargetPlatform == TargetPlatform.iOS ? 'native.ios' : 'native.android';
    final id = r.deviceId;
    coreLogger.log(
      BleLogLevel.values[r.level.clamp(0, BleLogLevel.error.index)],
      category,
      () => r.message,
      deviceId: id == null ? null : DeviceId(id),
    );
  }

  Future<void> _cancelSubscriptions() async {
    await _statesSub?.cancel();
    await _logsSub?.cancel();
    _statesSub = null;
    _logsSub = null;
  }

  void dispose() {
    _disposed = true;
    powerOff.clear();
    unawaited(_cancelSubscriptions());
    unawaited(changes.close());
  }
}
