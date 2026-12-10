part of 'fake.dart';

/// One member per PlatformErrorCode of the bridge, same names (a test keeps them in sync).
enum FakeErrorKind {
  /// notSupported.
  notSupported,

  /// permissionDenied.
  permissionDenied,

  /// poweredOff.
  poweredOff,

  /// misconfigured.
  misconfigured,

  /// timeout.
  timeout,

  /// connectionFailed.
  connectionFailed,

  /// disconnected.
  disconnected,

  /// gattError.
  gattError,

  /// notFound.
  notFound,

  /// busy.
  busy,

  /// scanThrottled.
  scanThrottled,

  /// resourceExhausted.
  resourceExhausted,

  /// advertiseDataTooLarge.
  advertiseDataTooLarge,

  /// invalidArgument.
  invalidArgument,

  /// cancelled.
  cancelled,

  /// unknown.
  unknown,
}

/// A recorded native call.
final class FakeCall {
  FakeCall._(this.operation, this.arguments, this.at);

  /// BlePlatform method name.
  final String operation;

  /// Arguments as passed to the bridge.
  final List<Object?> arguments;

  /// When the call was made (the install clock).
  final DateTime at;

  @override
  String toString() => '$operation$arguments';
}

// Every BleHostApi method of T-201a (ble_api.dart); failNext / delayNext / setLatency accept these.
const Set<String> _operations = {
  'initialize', 'getAdapterState', 'getCapabilities', 'checkPermissions', 'requestPermissions', //
  'requestEnable', 'openSettings', 'setNativeLogLevel', 'startScan', 'stopScan',
  'systemConnectedDevices', 'bondedDevices', 'knownDevices', 'startSystemConnectionEvents',
  'stopSystemConnectionEvents', 'connect', 'disconnect', 'discoverServices', 'readCharacteristic',
  'writeCharacteristic', 'readDescriptor', 'writeDescriptor', 'setNotifyMode',
  'beginReliableWrite', 'executeReliableWrite', 'abortReliableWrite', 'getMtu', 'maxWriteLength',
  'requestMtu', 'readRssi', 'requestConnectionPriority', 'setPreferredPhy', 'readPhy',
  'getBondState', 'createBond', 'removeBond',
};

final class _Failure {
  _Failure(this.operation, this.device, this.times, this.details);
  final String operation;
  final DeviceId? device;
  int times;
  final PlatformErrorDetails details;
}

final class _Delay {
  _Delay(this.operation, this.device, this.times, this.delay);
  final String operation;
  final DeviceId? device;
  int times;
  final Duration delay;
}

final class _Link {
  _Link(this.peripheral);
  final VirtualPeripheral peripheral;
  int mtu = 23;
  bool mtuExchanged = false;
  PlatformPhyInfo phy = PlatformPhyInfo(tx: PlatformPhy.le1M, rx: PlatformPhy.le1M);
  final Map<Object, int> handleOf = Map.identity();
  final Map<int, Object> attributeAt = {};
  int nextHandle = 1;
  List<(VirtualCharacteristic, Uint8List)>? reliable;
  final Map<VirtualCharacteristic, List<Completer<Uint8List>>> pendingReads = Map.identity();
  bool closed = false;

  /// Completes when the link closes; in-flight operations race against it.
  final Completer<void> lost = Completer<void>();

  /// A link the peer will terminate (control point "reject connections"): its operations wait for
  /// the drop and fail `disconnected`.
  bool doomed = false;

  int handle(Object attribute) => handleOf.putIfAbsent(attribute, () {
    final h = nextHandle++;
    attributeAt[h] = attribute;
    return h;
  });
}

final class _PendingConnect {
  final Completer<void> done = Completer<void>();
  bool ready = false; // the scripted latency has passed; waiting for the peripheral
}

/// The pending native scan-throttle windows of [fake] (one 30 s timer per scan start). They are
/// the OS's memory of recent starts, not something a test left running, so the conformance F
/// target leaves them out of harness.cleanup's pending-timer check. Not exported.
Set<Timer> scanThrottleTimers(FakeBle fake) => Set.unmodifiable(fake._throttleWindows);

/// A fake native side for `one_ble_connect` (api.md §10.2). Install it with [FakeBle.install].
///
/// Not simulated: `PlatformConnectOptions.autoConnect` (a pending connect behaves the same either
/// way; ReconnectPolicy.system is checked on the E/P targets, `reconnect.system`). Location
/// services off → scans run but report nothing; the core turns that into B-AD-6's error from
/// checkPermissions.
final class FakeBle extends _FakeState with _AdapterScan, _Connections, _Gatt, _Security {
  FakeBle._(super.profile, super._now);

  static FakeBle? _installed;
  static BlePlatform? _previous;

  /// Registers the fake as BlePlatform.instance and resets the core singletons, so each test
  /// starts clean. [now] is the core's clock, [random] drives reconnect jitter (seed it for exact
  /// backoff). [profile] null = FakeProfile.android34. [now] null = DateTime.now (see api.md §10.2
  /// "Time"). Installing again uninstalls the previous fake first.
  static FakeBle install({FakeProfile? profile, DateTime Function()? now, Random? random}) {
    if (_installed != null) uninstall();
    final fake = FakeBle._(profile ?? FakeProfile.android34, now ?? DateTime.now);
    _previous = BlePlatform.instance;
    BlePlatform.instance = fake;
    _installed = fake;
    installCore(now, random);
    return fake;
  }

  /// Closes every fake link/scan, restores the previous platform and resets the singletons.
  static void uninstall() {
    final fake = _installed;
    if (fake == null) return;
    fake._shutdown();
    BlePlatform.instance = _previous!;
    _installed = null;
    _previous = null;
    resetCore();
  }

  // ---------------------------------------------------------------------------------------------
  // Event streams.

  @override
  Stream<PlatformAdapterState> get adapterStates => _adapter.stream;

  @override
  Stream<PlatformScanEvent> get scanEvents => _scan.stream;

  @override
  Stream<PlatformConnectionEvent> get connectionEvents => _connection.stream;

  @override
  Stream<PlatformGattEvent> get gattEvents => _gatt.stream;

  @override
  Stream<PlatformSystemConnectionEvent> get systemConnectionEvents => _system.stream;

  @override
  Stream<PlatformLogRecord> get nativeLogs => _logs.stream;
}

/// State, knobs and plumbing shared by the area mixins.
abstract class _FakeState extends BlePlatform {
  _FakeState(this.profile, this._now);

  final DateTime Function() _now;

  /// Takes effect on the next getCapabilities (the core refreshes on poweredOn, B-LC-4).
  FakeProfile profile;

  /// Non-null → overall `misconfigured` with this fix text on check, request and prepare.
  String? misconfiguration;

  /// Location services (Android); default true.
  bool locationServicesOn = true;

  /// Android requestEnable dialog outcome (default true).
  bool enableRequestAccepted = true;

  // The controllers are closed in _shutdown.
  // ignore: close_sinks
  final _adapter = StreamController<PlatformAdapterState>.broadcast();
  // ignore: close_sinks
  final _scan = StreamController<PlatformScanEvent>.broadcast();
  // ignore: close_sinks
  final _connection = StreamController<PlatformConnectionEvent>.broadcast();
  // ignore: close_sinks
  final _gatt = StreamController<PlatformGattEvent>.broadcast();
  // ignore: close_sinks
  final _system = StreamController<PlatformSystemConnectionEvent>.broadcast();
  // ignore: close_sinks
  final _logs = StreamController<PlatformLogRecord>.broadcast();

  AdapterState _state = AdapterState.poweredOn;
  final Map<String, BlePermissionState> _permissions = {};
  final Map<String, BlePermissionState> _afterRequest = {};
  bool _scanForLocation = false;
  int _nativeLogLevel = 3;

  final Map<String, VirtualPeripheral> _peripherals = {};
  final Map<String, _Link> _links = {};
  final Map<String, _PendingConnect> _pending = {};

  final List<_Failure> _failures = [];
  final List<_Delay> _delays = [];
  final Map<String, Duration> _latency = {};
  final List<FakeCall> _calls = [];
  final Set<Timer> _timers = {};
  final Set<Timer> _peerTimers = {};

  int? _scanId;
  PlatformScanSettings? _scanSettings;
  List<PlatformScanFilter> _scanFilters = const [];
  bool _scanSilenced = false;
  int _recentScanStarts = 0;

  /// One 30 s timer per native scan start: the OS throttle window (see [scanThrottleTimers]).
  final Set<Timer> _throttleWindows = {};
  final Map<String, Timer> _scanTimers = {};

  /// iOS without duplicates: the advertisement last reported per device (coalesced until it changes).
  final Map<String, VirtualAdvertisement> _lastReported = {};

  ({List<String> services, List<String> ids})? _systemFilter;

  // ---------------------------------------------------------------------------------------------
  // Knobs.

  /// Native radio state; a change is emitted on adapterStates. Default poweredOn.
  AdapterState get nativeAdapterState => _state;
  set nativeAdapterState(AdapterState value) {
    if (value == _state) return;
    final wasOn = _state == AdapterState.poweredOn;
    _state = value;
    _adapter.add(PlatformAdapterState.values.byName(value.name));
    if (wasOn && value != AdapterState.poweredOn) _radioLost();
  }

  /// iOS profiles only (else StateError). Emits unknown, then [then] after [after] (the iOS plugin
  /// maps `resetting` to unknown).
  void simulateIosResetting({
    AdapterState then = AdapterState.poweredOn,
    Duration after = const Duration(milliseconds: 100),
  }) {
    if (!profile.isIos) throw StateError('simulateIosResetting needs an iOS profile');
    nativeAdapterState = AdapterState.unknown;
    _timer(after, () => nativeAdapterState = then);
  }

  /// What checkPermissions reports for [nativeName], and what it becomes after
  /// requestPermissions ([afterRequest]; null = unchanged). Names are the profile's (Android 31+:
  /// BLUETOOTH_SCAN, BLUETOOTH_CONNECT, BLUETOOTH_ADVERTISE, ACCESS_FINE_LOCATION; Android ≤ 30:
  /// ACCESS_FINE_LOCATION; iOS: CBManagerAuthorization); another name → ArgumentError.
  void setPermission(
    String nativeName,
    BlePermissionState state, {
    BlePermissionState? afterRequest,
  }) {
    if (!_permissionNames.contains(nativeName)) {
      throw ArgumentError.value(
        nativeName,
        'nativeName',
        'not a permission of ${profile.osVersion}',
      );
    }
    _permissions[nativeName] = state;
    if (afterRequest == null) {
      _afterRequest.remove(nativeName);
    } else {
      _afterRequest[nativeName] = afterRequest;
    }
  }

  /// Adds a scripted device.
  void addPeripheral(VirtualPeripheral peripheral) {
    if (_peripherals.containsKey(peripheral.id.value)) {
      throw ArgumentError.value(peripheral.id, 'peripheral', 'id already added');
    }
    if (peripheral._fake != null) throw StateError('peripheral is added to another fake');
    peripheral._fake = this as FakeBle;
    _peripherals[peripheral.id.value] = peripheral;
    if (_scanId != null) _startReports(peripheral);
    _retryConnect(peripheral.id.value);
  }

  /// Removes a device; drops its link like going out of range (HCI 0x08).
  void removePeripheral(DeviceId id) {
    _dropLink(id.value, 0x08);
    _scanTimers.remove(id.value)?.cancel();
    _peripherals.remove(id.value)?._fake = null;
  }

  /// Added devices.
  List<VirtualPeripheral> get peripherals => List.unmodifiable(_peripherals.values);

  /// The next [times] calls of [operation] fail as the OS would. [operation] is a BlePlatform
  /// method name (ble_api.dart BleHostApi); an unknown name → ArgumentError. [device] limits it to
  /// calls for that device. [nativeDomain] null = the profile's ATT domain: "gatt" on Android,
  /// "CBATTErrorDomain" on iOS.
  void failNext(
    String operation, {
    required FakeErrorKind kind,
    int? nativeCode,
    String? nativeName,
    String? nativeDomain,
    int times = 1,
    List<String>? permissions,
    DeviceId? device,
  }) {
    _checkOperation(operation);
    if (times < 1) return;
    _failures.add(
      _Failure(
        operation,
        device,
        times,
        PlatformErrorDetails(
          code: PlatformErrorCode.values.byName(kind.name),
          nativeCode: nativeCode,
          nativeName: nativeName,
          nativeDomain: nativeDomain ?? _attDomain,
          permissions: permissions,
        ),
      ),
    );
  }

  /// The running scan fails later, like Android onScanFailed: one error scan event with its scanId.
  /// [nativeDomain] null = the profile's scan domain: "scan" on Android, "CBErrorDomain" on iOS.
  void failScan({
    required FakeErrorKind kind,
    int? nativeCode,
    String? nativeName,
    String? nativeDomain,
  }) {
    final id = _scanId;
    if (id == null) throw StateError('no scan is running');
    _failScan(
      id,
      PlatformErrorDetails(
        code: PlatformErrorCode.values.byName(kind.name),
        nativeCode: nativeCode,
        nativeName: nativeName,
        nativeDomain: nativeDomain ?? _scanDomain,
      ),
    );
  }

  /// The next [times] completions of [operation] are delayed by [delay] (on top of the latency).
  void delayNext(String operation, Duration delay, {int times = 1, DeviceId? device}) {
    _checkOperation(operation);
    if (times < 1) return;
    _delays.add(_Delay(operation, device, times, delay));
  }

  /// Every completion of [operation] is delayed by [latency] (default zero).
  void setLatency(String operation, Duration latency) {
    _checkOperation(operation);
    _latency[operation] = latency;
  }

  /// Recorded native calls, oldest first.
  List<FakeCall> get calls => List.unmodifiable(_calls);

  /// Forgets the recorded calls.
  void clearCalls() => _calls.clear();

  // ---------------------------------------------------------------------------------------------
  // Plumbing.

  bool get _ios => profile.isIos;
  int get _api => profile.androidApi ?? 0;
  String get _attDomain => _ios ? 'CBATTErrorDomain' : 'gatt';
  String get _scanDomain => _ios ? 'CBErrorDomain' : 'scan';
  bool _has(String capability) => profileHas(profile, capability);

  void _checkOperation(String operation) {
    if (!_operations.contains(operation)) {
      throw ArgumentError.value(operation, 'operation', 'not a BlePlatform method');
    }
  }

  Timer _timer(Duration delay, void Function() callback) {
    late final Timer timer;
    timer = Timer(delay, () {
      _timers.remove(timer);
      callback();
    });
    _timers.add(timer);
    return timer;
  }

  /// A periodic timer owned by a virtual peripheral; cancelled by initialize and uninstall.
  Timer _peerPeriodic(Duration period, void Function(Timer) callback) {
    final timer = Timer.periodic(period, callback);
    _peerTimers.add(timer);
    return timer;
  }

  Future<void> _sleep(Duration delay) {
    final done = Completer<void>();
    _timer(delay, done.complete);
    return done.future;
  }

  void _record(String operation, List<Object?> arguments, {String? deviceId}) {
    _calls.add(FakeCall._(operation, List.unmodifiable(arguments), _now()));
    if (_nativeLogLevel == 0) {
      _logs.add(PlatformLogRecord(level: 0, message: '$operation$arguments', deviceId: deviceId));
    }
  }

  PlatformException? _takeFailure(String operation, String? deviceId) {
    for (final f in _failures) {
      if (f.operation != operation || (f.device != null && f.device!.value != deviceId)) continue;
      if (--f.times <= 0) _failures.remove(f);
      return _exception(f.details, 'scripted failure of $operation');
    }
    return null;
  }

  Duration _delayFor(String operation, String? deviceId) {
    var total = _latency[operation] ?? Duration.zero;
    for (final d in _delays) {
      if (d.operation != operation || (d.device != null && d.device!.value != deviceId)) continue;
      if (--d.times <= 0) _delays.remove(d);
      total += d.delay;
      break;
    }
    return total;
  }

  PlatformException _exception(PlatformErrorDetails details, String message) =>
      PlatformException(code: details.code.name, message: message, details: details);

  PlatformException _error(
    PlatformErrorCode code,
    String message, {
    int? nativeCode,
    String? nativeName,
    String? nativeDomain,
    List<String>? permissions,
  }) => _exception(
    PlatformErrorDetails(
      code: code,
      nativeCode: nativeCode,
      nativeName: nativeName,
      nativeDomain: nativeDomain,
      permissions: permissions,
    ),
    message,
  );

  PlatformException _att(int code) => _error(
    PlatformErrorCode.gattError,
    'ATT error 0x${code.toRadixString(16)}',
    nativeCode: code,
    nativeDomain: _attDomain,
  );

  PlatformException _notSupported(String what) =>
      _error(PlatformErrorCode.notSupported, '$what is not supported by this profile');

  /// Runs a call: records it, takes a scripted failure, waits latency + delay, then [body].
  Future<T> _run<T>(
    String operation,
    List<Object?> arguments,
    FutureOr<T> Function() body, {
    String? deviceId,
  }) async {
    _record(operation, arguments, deviceId: deviceId);
    final failure = _takeFailure(operation, deviceId);
    final wait = _delayFor(operation, deviceId);
    if (wait > Duration.zero) await _sleep(wait);
    if (failure != null) throw failure;
    return body();
  }

  /// Like [_run] for a call on a link: fails `disconnected` when the link is gone at completion.
  Future<T> _onLink<T>(
    String operation,
    String deviceId,
    List<Object?> arguments,
    FutureOr<T> Function(_Link link) body,
  ) {
    final link = _links[deviceId];
    return _run(operation, [deviceId, ...arguments], deviceId: deviceId, () {
      PlatformException gone() =>
          _error(PlatformErrorCode.disconnected, 'not connected to $deviceId');
      if (link == null || link.closed) throw gone();
      // A link drop while the operation is in flight fails it, like the OS does.
      final result = link.doomed ? Completer<T>().future : Future.sync(() => body(link));
      return Future.any([result, link.lost.future.then<T>((_) => throw gone())]);
    });
  }

  T _attribute<T>(_Link link, int handle) {
    final a = link.attributeAt[handle];
    if (a is T) return a;
    throw _error(PlatformErrorCode.notFound, 'no attribute with handle $handle');
  }

  void _shutdown() {
    for (final t in [..._timers, ..._scanTimers.values, ..._peerTimers]) {
      t.cancel();
    }
    _timers.clear();
    _throttleWindows.clear();
    _peerTimers.clear();
    _scanTimers.clear();
    for (final p in _peripherals.values) {
      _resetSubscriptions(p);
      p._fake = null;
    }
    for (final c in [_adapter, _scan, _connection, _gatt, _system, _logs]) {
      unawaited(c.close());
    }
  }

  // Implemented by the area mixins (part files).
  void _startReports(VirtualPeripheral p);
  void _failScan(int scanId, PlatformErrorDetails error);
  void _retryConnect(String deviceId);
  void _dropLink(String deviceId, int reason);
  void _closeLink(_Link link);
  void _resetSubscriptions(VirtualPeripheral p);
  void _setMtu(_Link link, int mtu);
  Set<String> get _permissionNames;
  void _radioLost();
  void _requirePoweredOn();
  void _requirePermissions(List<String> names);
}
