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

/// The Bluetooth radio: its state, what it can do, the system screens and the logs (api.md §2).
///
/// Permissions and `prepare()` arrive with T-204b.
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

  /// Initializes once. The future is stored before anything runs, so a synchronous throw from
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

  /// Runs a platform call after initialization; errors become [BleException]s and are logged.
  Future<T> call<T>(String operation, Future<T> Function(BlePlatform p) body) async {
    final p = await ready();
    try {
      return await body(p);
    } catch (e) {
      final error = toBleException(e, ErrorContext(operation: operation));
      coreLogger.log(BleLogLevel.warning, _category, () => '$operation failed', error: error);
      throw error;
    }
  }

  Future<void> requireRadio() async {
    await ready();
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
    switch (state) {
      case AdapterState.poweredOn:
        return;
      case AdapterState.unauthorized:
        throw const BlePermissionDenied(message: 'Bluetooth is not authorized for this app');
      case final s:
        throw BlePoweredOff(message: 'Bluetooth is ${s?.name ?? AdapterState.unknown.name}');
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
