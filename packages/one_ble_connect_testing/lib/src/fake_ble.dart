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

/// A fake native side for `one_ble_connect` (api.md §10.2). Install it with [FakeBle.install].
final class FakeBle extends BlePlatform {
  FakeBle._(this.profile, this._now);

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

  final DateTime Function() _now;

  /// Takes effect on the next getCapabilities (the core refreshes on poweredOn, B-LC-4).
  FakeProfile profile;

  /// Non-null → overall `misconfigured` with this fix text on check, request and prepare.
  String? misconfiguration;

  /// Location services (Android); default true.
  bool locationServicesOn = true;

  /// Android requestEnable dialog outcome (default true).
  bool enableRequestAccepted = true;

  final _adapter = StreamController<PlatformAdapterState>.broadcast();
  final _scan = StreamController<PlatformScanEvent>.broadcast();
  final _connection = StreamController<PlatformConnectionEvent>.broadcast();
  final _gatt = StreamController<PlatformGattEvent>.broadcast();
  final _system = StreamController<PlatformSystemConnectionEvent>.broadcast();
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

  int? _scanId;
  PlatformScanSettings? _scanSettings;
  List<PlatformScanFilter> _scanFilters = const [];
  bool _scanSilenced = false;
  int _recentScanStarts = 0;
  final Map<String, Timer> _scanTimers = {};
  final Set<String> _reportedOnce = {};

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
    peripheral._fake = this;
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

  static PlatformException _exception(PlatformErrorDetails details, String message) =>
      PlatformException(code: details.code.name, message: message, details: details);

  static PlatformException _error(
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

  static PlatformException _notSupported(String what) =>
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
      if (link == null || link.closed) {
        throw _error(PlatformErrorCode.disconnected, 'not connected to $deviceId');
      }
      return body(link);
    });
  }

  T _attribute<T>(_Link link, int handle) {
    final a = link.attributeAt[handle];
    if (a is T) return a;
    throw _error(PlatformErrorCode.notFound, 'no attribute with handle $handle');
  }

  void _shutdown() {
    for (final t in [..._timers, ..._scanTimers.values]) {
      t.cancel();
    }
    _timers.clear();
    _scanTimers.clear();
    for (final p in _peripherals.values) {
      _resetSubscriptions(p);
      p._fake = null;
    }
    for (final c in [_adapter, _scan, _connection, _gatt, _system, _logs]) {
      unawaited(c.close());
    }
  }

  // ---------------------------------------------------------------------------------------------
  // Adapter, permissions, capabilities.

  @override
  Future<void> initialize() => _run('initialize', const [], () {
    // A new Dart side: native closes everything it opened before (B-LC-3), without events.
    _stopScan();
    _systemFilter = null;
    for (final id in [..._pending.keys]) {
      _pending
          .remove(id)!
          .done
          .completeError(_error(PlatformErrorCode.cancelled, 'initialize closed the attempt'));
    }
    for (final link in [..._links.values]) {
      _closeLink(link);
    }
  });

  @override
  Future<PlatformAdapterState> getAdapterState() =>
      _run('getAdapterState', const [], () => PlatformAdapterState.values.byName(_state.name));

  @override
  Future<PlatformCapabilities> getCapabilities() =>
      _run('getCapabilities', const [], () => platformCapabilities(profile));

  Set<String> get _permissionNames {
    if (_ios) return const {'CBManagerAuthorization'};
    if (_api >= 31) {
      return const {
        'BLUETOOTH_SCAN',
        'BLUETOOTH_CONNECT',
        'BLUETOOTH_ADVERTISE',
        'ACCESS_FINE_LOCATION',
      };
    }
    return const {'ACCESS_FINE_LOCATION'};
  }

  List<String> _namesFor(List<PlatformRole> roles, bool scanForLocation) {
    final central = roles.contains(PlatformRole.central);
    final peripheral = roles.contains(PlatformRole.peripheral);
    if (_ios) return const ['CBManagerAuthorization'];
    if (_api >= 31) {
      return [
        if (central) 'BLUETOOTH_SCAN',
        if (central || peripheral) 'BLUETOOTH_CONNECT',
        if (peripheral) 'BLUETOOTH_ADVERTISE',
        if (central && scanForLocation) 'ACCESS_FINE_LOCATION',
      ];
    }
    return [if (central) 'ACCESS_FINE_LOCATION'];
  }

  BlePermissionState _permission(String name) => _permissions[name] ?? BlePermissionState.granted;

  bool get _needsLocationServices => !_ios && (_api <= 30 || _scanForLocation);

  PlatformPermissionStatus _status(List<PlatformRole> roles, bool scanForLocation) {
    _scanForLocation = scanForLocation;
    final details = {
      for (final n in _namesFor(roles, scanForLocation))
        n: PlatformPermissionState.values.byName(_permission(n).name),
    };
    final states = details.values;
    final PlatformReadiness overall;
    if (misconfiguration != null) {
      overall = PlatformReadiness.misconfigured;
    } else if (states.contains(PlatformPermissionState.permanentlyDenied)) {
      overall = PlatformReadiness.permissionPermanentlyDenied;
    } else if (states.any(
      (s) =>
          s == PlatformPermissionState.denied ||
          s == PlatformPermissionState.notDetermined ||
          s == PlatformPermissionState.restricted,
    )) {
      overall = PlatformReadiness.permissionDenied;
    } else if (roles.contains(PlatformRole.central) &&
        _needsLocationServices &&
        !locationServicesOn) {
      overall = PlatformReadiness.locationServicesOff;
    } else {
      overall = PlatformReadiness.ready;
    }
    return PlatformPermissionStatus(
      overall: overall,
      details: details,
      misconfiguration: misconfiguration,
    );
  }

  @override
  Future<PlatformPermissionStatus> checkPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) => _run('checkPermissions', [roles, scanForLocation], () => _status(roles, scanForLocation));

  @override
  Future<PlatformPermissionStatus> requestPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) => _run('requestPermissions', [roles, scanForLocation], () {
    if (misconfiguration == null) {
      for (final n in _namesFor(roles, scanForLocation)) {
        final after = _afterRequest[n];
        if (after != null) _permissions[n] = after;
      }
    }
    return _status(roles, scanForLocation);
  });

  void _requirePermissions(List<String> names) {
    final missing = [
      for (final n in names)
        if (_permission(n) != BlePermissionState.granted &&
            _permission(n) != BlePermissionState.notRequired)
          n,
    ];
    if (missing.isNotEmpty) {
      throw _error(PlatformErrorCode.permissionDenied, 'missing $missing', permissions: missing);
    }
  }

  void _requirePoweredOn() {
    if (_state != AdapterState.poweredOn) {
      throw _error(PlatformErrorCode.poweredOff, 'adapter is ${_state.name}');
    }
  }

  @override
  Future<bool> requestEnable() => _run('requestEnable', const [], () {
    if (!_has('requestEnable')) throw _notSupported('requestEnable');
    if (_state == AdapterState.poweredOn) return true;
    if (!enableRequestAccepted) return false;
    nativeAdapterState = AdapterState.turningOn;
    nativeAdapterState = AdapterState.poweredOn;
    return true;
  });

  @override
  Future<void> openSettings(PlatformSettingsPage page) => _run('openSettings', [page], () {});

  @override
  Future<void> setNativeLogLevel(int level) =>
      _run('setNativeLogLevel', [level], () => _nativeLogLevel = level);

  void _radioLost() {
    _stopScan();
    for (final id in [..._pending.keys]) {
      _pending.remove(id)!.done.completeError(_error(PlatformErrorCode.poweredOff, 'radio off'));
      _connection.add(
        PlatformConnectionEvent(deviceId: id, state: PlatformConnectionState.disconnected),
      );
    }
    for (final id in [..._links.keys]) {
      _dropLink(id, 0x16);
    }
  }

  // ---------------------------------------------------------------------------------------------
  // Scanning.

  @override
  Future<void> startScan(
    int scanId,
    List<PlatformScanFilter> filters,
    PlatformScanSettings settings,
  ) => _run('startScan', [scanId, filters, settings], () {
    _requirePoweredOn();
    _requirePermissions([
      if (_ios) 'CBManagerAuthorization' else if (_api >= 31) 'BLUETOOTH_SCAN',
      if (!_ios && _api <= 30) 'ACCESS_FINE_LOCATION',
    ]);
    _stopScan();
    _recentScanStarts++;
    _timer(const Duration(seconds: 30), () => _recentScanStarts--);
    final throttled = profile.nativeScanThrottle != FakeScanThrottle.none && _recentScanStarts > 5;
    _scanId = scanId;
    _scanFilters = filters;
    _scanSettings = settings;
    _scanSilenced = throttled;
    if (throttled && profile.nativeScanThrottle == FakeScanThrottle.error) {
      final details = PlatformErrorDetails(
        code: PlatformErrorCode.scanThrottled,
        nativeCode: 6,
        nativeName: 'SCAN_FAILED_SCANNING_TOO_FREQUENTLY',
        nativeDomain: 'scan',
      );
      _timer(Duration.zero, () => _failScan(scanId, details));
      return;
    }
    _peripherals.values.forEach(_startReports);
  });

  @override
  Future<void> stopScan() => _run('stopScan', const [], _stopScan);

  void _stopScan() {
    _scanId = null;
    for (final t in _scanTimers.values) {
      t.cancel();
    }
    _scanTimers.clear();
    _reportedOnce.clear();
  }

  void _failScan(int scanId, PlatformErrorDetails error) {
    if (_scanId != scanId) return;
    _stopScan();
    _scan.add(PlatformScanEvent(scanId: scanId, error: error));
  }

  void _startReports(VirtualPeripheral p) {
    if (_scanSilenced) return;
    _timer(Duration.zero, () => _report(p));
    _scanTimers[p.id.value] = Timer.periodic(p.advertisement.interval, (_) => _report(p));
  }

  void _report(VirtualPeripheral p) {
    final scanId = _scanId;
    final settings = _scanSettings;
    if (scanId == null || settings == null || _peripherals[p.id.value] != p || !p.advertising) {
      return;
    }
    if (_needsLocationServices && !locationServicesOn) return;
    final adv = p.advertisement;
    if (adv.extended && (settings.legacyOnly || !_has('extendedAdvertisingScan'))) return;
    // Android applies the address filter natively; the core re-applies every filter (B-SC-3).
    if (!_ios &&
        _scanFilters.isNotEmpty &&
        !_scanFilters.any((f) => f.address == null || f.address == adv.address)) {
      return;
    }
    if (_ios && !settings.allowDuplicates && !_reportedOnce.add(p.id.value)) return;
    _scan.add(PlatformScanEvent(scanId: scanId, result: _scanResult(p)));
  }

  PlatformScanResult _scanResult(VirtualPeripheral p) {
    final adv = p.advertisement;
    final a = adv.advertisingData;
    final r = adv.scanResponse;
    final manufacturer = <int, Uint8List>{
      for (final part in [a, ?r])
        for (final MapEntry(:key, :value) in part.manufacturerData.entries)
          key: Uint8List.fromList(value),
    };
    final beacon = manufacturer[0x004c];
    if (_ios && beacon != null && beacon.length >= 2 && beacon[0] == 0x02 && beacon[1] == 0x15) {
      manufacturer.remove(0x004c); // iOS withholds iBeacon frames
    }
    final android26 = !_ios && _api >= 26;
    PlatformPhy phy(AdvertisementPhy x) =>
        android26 ? PlatformPhy.values.byName(x.name) : PlatformPhy.unknown;
    final txPower = a.includeTxPower || (r?.includeTxPower ?? false);
    return PlatformScanResult(
      deviceId: p.id.value,
      name: p._name,
      rssi: p.rssi,
      timestampMicros: _now().microsecondsSinceEpoch,
      localName: r?.localName ?? a.localName,
      serviceUuids: {
        for (final u in [...a.serviceUuids, ...?r?.serviceUuids]) u.value,
      }.toList(),
      solicitedServiceUuids: [for (final u in adv.solicitedServiceUuids) u.value],
      manufacturerData: manufacturer,
      serviceData: {
        for (final part in [a, ?r])
          for (final MapEntry(:key, :value) in part.serviceData.entries)
            key.value: Uint8List.fromList(value),
      },
      txPowerLevel: txPower ? adv.txPowerLevel : null,
      connectable: _ios || _api >= 26 ? adv.connectable : null,
      rawBytes: _has('rawAdvertisementBytes') ? _rawBytes(adv) : null,
      primaryPhy: phy(adv.primaryPhy),
      secondaryPhy: phy(adv.secondaryPhy),
    );
  }

  static Uint8List _rawBytes(VirtualAdvertisement adv) {
    Uint8List encode(AdvertiseData d, {required int? flags, required bool solicited}) =>
        encodeAdvertisingData(
          flags: flags,
          localName: d.localName,
          serviceUuids: d.serviceUuids,
          solicitedServiceUuids: solicited ? adv.solicitedServiceUuids : const [],
          serviceData: d.serviceData,
          manufacturerData: d.manufacturerData,
          txPowerLevel: d.includeTxPower ? adv.txPowerLevel : null,
        );
    final r = adv.scanResponse;
    return Uint8List.fromList([
      ...encode(adv.advertisingData, flags: 0x06, solicited: r == null),
      if (r != null) ...encode(r, flags: null, solicited: true),
    ]);
  }

  // ---------------------------------------------------------------------------------------------
  // System devices.

  PlatformDevice _device(VirtualPeripheral p) =>
      PlatformDevice(deviceId: p.id.value, name: p._name);

  bool _offersService(VirtualPeripheral p, List<String> uuids) =>
      p.services.any((s) => uuids.contains(s.uuid.value));

  @override
  Future<List<PlatformDevice>> systemConnectedDevices(List<String> serviceUuids) =>
      _run('systemConnectedDevices', [serviceUuids], () {
        if (!_has('systemConnectedDevices')) throw _notSupported('systemConnectedDevices');
        return [
          for (final p in _peripherals.values)
            if ((p.systemConnected || p.connected) && (!_ios || _offersService(p, serviceUuids)))
              _device(p),
        ];
      });

  @override
  Future<List<PlatformDevice>> bondedDevices() => _run('bondedDevices', const [], () {
    if (!_has('bondedDeviceList')) throw _notSupported('bondedDevices');
    return [
      for (final p in _peripherals.values)
        if (p.bonded) _device(p),
    ];
  });

  @override
  Future<List<PlatformDevice>> knownDevices(List<String> deviceIds) =>
      _run('knownDevices', [deviceIds], () {
        return [
          for (final id in deviceIds)
            if (_peripherals[id] case final p?) _device(p),
        ];
      });

  @override
  Future<void> startSystemConnectionEvents(List<String> serviceUuids, List<String> deviceIds) =>
      _run('startSystemConnectionEvents', [serviceUuids, deviceIds], () {
        // Android needs a CDM association, which the central fake does not model (ADR-0010).
        if (!_ios || !_has('systemConnectionEvents')) {
          throw _notSupported('systemConnectionEvents');
        }
        _systemFilter = (services: serviceUuids, ids: deviceIds);
      });

  @override
  Future<void> stopSystemConnectionEvents() =>
      _run('stopSystemConnectionEvents', const [], () => _systemFilter = null);

  void _systemConnectionChanged(VirtualPeripheral p) {
    final f = _systemFilter;
    if (f == null || !(f.ids.contains(p.id.value) || _offersService(p, f.services))) return;
    _system.add(PlatformSystemConnectionEvent(deviceId: p.id.value, connected: p.systemConnected));
  }

  // ---------------------------------------------------------------------------------------------
  // Connections.

  void _connectionEvent(String id, PlatformConnectionState state, [PlatformErrorDetails? error]) =>
      _connection.add(PlatformConnectionEvent(deviceId: id, state: state, error: error));

  @override
  Future<void> connect(String deviceId, PlatformConnectOptions options) {
    _record('connect', [deviceId, options], deviceId: deviceId);
    try {
      _requirePoweredOn();
      _requirePermissions([
        if (_ios) 'CBManagerAuthorization' else if (_api >= 31) 'BLUETOOTH_CONNECT',
      ]);
    } on PlatformException catch (e) {
      return Future.error(e);
    }
    if (_links.containsKey(deviceId)) return Future.value();
    final existing = _pending[deviceId];
    if (existing != null) return existing.done.future;
    final pending = _pending[deviceId] = _PendingConnect();
    _connectionEvent(deviceId, PlatformConnectionState.connecting);
    final failure = _takeFailure('connect', deviceId);
    _timer(_delayFor('connect', deviceId), () {
      if (_pending[deviceId] != pending) return; // cancelled meanwhile
      if (failure != null) {
        _pending.remove(deviceId);
        pending.done.completeError(failure);
        _connectionEvent(
          deviceId,
          PlatformConnectionState.disconnected,
          failure.details as PlatformErrorDetails,
        );
        return;
      }
      pending.ready = true;
      _retryConnect(deviceId);
    });
    return pending.done.future;
  }

  /// Completes a pending connect once its peripheral is added, advertising and connectable.
  void _retryConnect(String deviceId) {
    final pending = _pending[deviceId];
    final p = _peripherals[deviceId];
    if (pending == null || !pending.ready || p == null) return;
    if (!p.advertising || !p.advertisement.connectable) return;
    _pending.remove(deviceId);
    final link = _links[deviceId] = _Link(p);
    _connectionEvent(deviceId, PlatformConnectionState.connected);
    pending.done.complete();
    if (profile.mtuBehaviour == FakeMtuBehaviour.iosAutomatic) {
      _setMtu(link, min(profile.osMaxMtu, p.maxMtu));
    }
    if (p._rejectConnections > 0) {
      p._rejectConnections--;
      _timer(const Duration(milliseconds: 50), () {
        if (_links[deviceId] == link) _dropLink(deviceId, 0x13);
      });
    }
  }

  @override
  Future<void> disconnect(String deviceId) =>
      _run('disconnect', [deviceId], deviceId: deviceId, () {
        final pending = _pending.remove(deviceId);
        if (pending != null) {
          pending.done.completeError(_error(PlatformErrorCode.cancelled, 'connect cancelled'));
          _connectionEvent(deviceId, PlatformConnectionState.disconnected);
        }
        final link = _links[deviceId];
        if (link != null) {
          _connectionEvent(deviceId, PlatformConnectionState.disconnecting);
          _closeLink(link);
          _connectionEvent(deviceId, PlatformConnectionState.disconnected);
        }
      });

  void _closeLink(_Link link) {
    link.closed = true;
    _links.remove(link.peripheral.id.value);
    _resetSubscriptions(link.peripheral);
    final error = _error(PlatformErrorCode.disconnected, 'link lost');
    for (final reads in link.pendingReads.values) {
      for (final c in reads) {
        if (!c.isCompleted) c.completeError(error);
      }
    }
  }

  static void _resetSubscriptions(VirtualPeripheral p) {
    void visit(VirtualService s) {
      for (final c in s.characteristics) {
        c._subscription = null;
      }
      s.included.forEach(visit);
    }

    p.services.forEach(visit);
  }

  /// Link lost with HCI [reason] (peer drop, out of range, radio off).
  void _dropLink(String deviceId, int reason) {
    final link = _links[deviceId];
    if (link == null) return;
    _closeLink(link);
    _connectionEvent(
      deviceId,
      PlatformConnectionState.disconnected,
      PlatformErrorDetails(
        code: PlatformErrorCode.disconnected,
        nativeCode: reason,
        nativeDomain: _ios ? 'CBErrorDomain' : 'gattStack',
      ),
    );
  }

  // ---------------------------------------------------------------------------------------------
  // GATT client.

  static int _propertyBits(CharacteristicProperties p) =>
      (p.read ? 0x02 : 0) |
      (p.writeWithoutResponse ? 0x04 : 0) |
      (p.write ? 0x08 : 0) |
      (p.notify ? 0x10 : 0) |
      (p.indicate ? 0x20 : 0);

  @override
  Future<List<PlatformService>> discoverServices(String deviceId) =>
      _onLink('discoverServices', deviceId, const [], (link) {
        final all = <VirtualService>[];
        void visit(VirtualService s) {
          if (all.any((x) => identical(x, s))) return;
          all.add(s);
          s.included.forEach(visit);
        }

        link.peripheral.services.forEach(visit);
        return [
          for (final s in all)
            PlatformService(
              uuid: s.uuid.value,
              handle: link.handle(s),
              isPrimary: s.primary,
              characteristics: [
                for (final c in s.characteristics)
                  PlatformCharacteristic(
                    uuid: c.uuid.value,
                    handle: link.handle(c),
                    properties: _propertyBits(c.properties),
                    descriptors: [
                      for (final d in c.descriptors)
                        PlatformDescriptor(uuid: d.uuid.value, handle: link.handle(d)),
                    ],
                  ),
              ],
              includedServiceHandles: [for (final i in s.included) link.handle(i)],
            ),
        ];
      });

  void _servicesChanged(VirtualPeripheral p) {
    final link = _links[p.id.value];
    if (link == null) return;
    final alive = <Object>{};
    void visit(VirtualService s) {
      alive.add(s);
      for (final c in s.characteristics) {
        alive
          ..add(c)
          ..addAll(c.descriptors);
      }
      s.included.forEach(visit);
    }

    p.services.forEach(visit);
    final removed = [
      for (final a in link.handleOf.keys)
        if (!alive.any((x) => identical(x, a))) a,
    ];
    for (final a in removed) {
      link.attributeAt.remove(link.handleOf.remove(a));
    }
    if (_has('servicesChangedEvent')) {
      _gatt.add(
        PlatformGattEvent(deviceId: p.id.value, kind: PlatformGattEventKind.servicesChanged),
      );
    }
  }

  /// Control point "reject next" / "delay next": applied to the next ATT request of [p].
  Future<void> _peerRequest(VirtualPeripheral p) async {
    final delay = p._delayNext;
    p._delayNext = null;
    if (delay != null) await _sleep(delay);
    final reject = p._rejectNext;
    p._rejectNext = null;
    if (reject != null) throw _att(reject);
  }

  Future<Uint8List> _readValue(VirtualPeripheral p, VirtualCharacteristic c) async {
    await _peerRequest(p);
    final perm = c.permissions;
    if (!c.properties.read || !(perm.read || perm.encryptedRead)) {
      throw _att(GattStatus.readNotPermitted.code);
    }
    if (perm.encryptedRead && !p.bonded) throw _att(GattStatus.insufficientAuthentication.code);
    final List<int> value;
    try {
      value = await (c.onRead?.call() ?? c.value);
    } on VirtualAttError catch (e) {
      throw _att(e.status.code);
    }
    if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
    return Uint8List.fromList(value);
  }

  void _emitNotification(_Link link, VirtualCharacteristic c, Uint8List value) {
    final handle = link.handleOf[c];
    if (handle == null || c.subscription == null || link.closed) return;
    _gatt.add(
      PlatformGattEvent(
        deviceId: link.peripheral.id.value,
        kind: PlatformGattEventKind.notification,
        characteristicHandle: handle,
        value: value,
      ),
    );
  }

  void _notify(VirtualPeripheral p, VirtualCharacteristic c, Uint8List value) {
    final link = _links[p.id.value];
    if (link == null) return;
    if (profile.readCompletesWithNotification) {
      for (final read in link.pendingReads.remove(c) ?? const <Completer<Uint8List>>[]) {
        if (!read.isCompleted) read.complete(value);
      }
    }
    _emitNotification(link, c, value);
  }

  @override
  Future<Uint8List> readCharacteristic(String deviceId, int characteristicHandle) =>
      _onLink('readCharacteristic', deviceId, [characteristicHandle], (link) {
        final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
        final p = link.peripheral;
        final read = Completer<Uint8List>();
        final reads = link.pendingReads.putIfAbsent(c, () => [])..add(read);
        if (p._notifyDuringNextRead && c.subscription != null) {
          p._notifyDuringNextRead = false;
          c.notify();
        }
        unawaited(
          _readValue(p, c).then(
            (value) {
              reads.remove(read);
              if (read.isCompleted) {
                // The read was answered by a notification (B-GR-2): the response arrives as one.
                _emitNotification(link, c, value);
              } else {
                read.complete(value);
                // iOS cannot tell a read response from a notification on a subscribed value.
                if (_ios) _emitNotification(link, c, value);
              }
            },
            onError: (Object e, StackTrace s) {
              reads.remove(read);
              if (!read.isCompleted) read.completeError(e, s);
            },
          ),
        );
        return read.future;
      });

  /// Checks a characteristic write as the peer would; throws the ATT error.
  void _checkWrite(VirtualPeripheral p, VirtualCharacteristic c, Uint8List value, bool response) {
    final perm = c.permissions;
    final allowed = response ? c.properties.write : c.properties.writeWithoutResponse;
    if (!allowed || !(perm.write || perm.encryptedWrite)) {
      throw _att(GattStatus.writeNotPermitted.code);
    }
    if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
    if (perm.encryptedWrite && !p.bonded) throw _att(GattStatus.insufficientAuthentication.code);
  }

  Future<void> _applyWrite(VirtualCharacteristic c, Uint8List value, bool response) async {
    try {
      final onWrite = c.onWrite;
      if (onWrite == null) {
        c.value = Uint8List.fromList(value);
      } else {
        await onWrite(Uint8List.fromList(value), response);
      }
    } on VirtualAttError catch (e) {
      throw _att(e.status.code);
    }
  }

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    int characteristicHandle,
    Uint8List value,
    PlatformWriteType type,
  ) => _onLink('writeCharacteristic', deviceId, [characteristicHandle, value, type], (link) async {
    final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
    final p = link.peripheral;
    final response = type == PlatformWriteType.withResponse;
    try {
      await _peerRequest(p);
      _checkWrite(p, c, value, response);
      final reliable = link.reliable;
      if (reliable != null && response) {
        reliable.add((c, Uint8List.fromList(value)));
      } else {
        await _applyWrite(c, value, response);
      }
    } on PlatformException {
      if (response) rethrow; // a write without response gets no answer, so no error either
    }
  });

  @override
  Future<Uint8List> readDescriptor(String deviceId, int descriptorHandle) =>
      _onLink('readDescriptor', deviceId, [descriptorHandle], (link) async {
        final d = _attribute<VirtualDescriptor>(link, descriptorHandle);
        final p = link.peripheral;
        await _peerRequest(p);
        if (!(d.permissions.read || d.permissions.encryptedRead)) {
          throw _att(GattStatus.readNotPermitted.code);
        }
        if (d.permissions.encryptedRead && !p.bonded) {
          throw _att(GattStatus.insufficientAuthentication.code);
        }
        final owner = d._owner;
        if (d.uuid == _cccdUuid && owner != null) {
          return Uint8List.fromList([_cccdBits(owner.subscription), 0]);
        }
        return Uint8List.fromList(d.value);
      });

  static int _cccdBits(SubscribeMode? mode) => switch (mode) {
    SubscribeMode.notify => 1,
    SubscribeMode.indicate => 2,
    _ => 0,
  };

  @override
  Future<void> writeDescriptor(String deviceId, int descriptorHandle, Uint8List value) =>
      _onLink('writeDescriptor', deviceId, [descriptorHandle, value], (link) async {
        final d = _attribute<VirtualDescriptor>(link, descriptorHandle);
        final p = link.peripheral;
        final owner = d._owner;
        if (d.uuid == _cccdUuid && owner != null) {
          // CoreBluetooth refuses CCCD writes; Android writes it like any descriptor.
          if (_ios) throw _notSupported('writing the CCCD');
          final mode = value.isEmpty
              ? null
              : value[0] & 1 != 0
              ? SubscribeMode.notify
              : value[0] & 2 != 0
              ? SubscribeMode.indicate
              : null;
          return _writeCccd(p, owner, mode);
        }
        await _peerRequest(p);
        if (!(d.permissions.write || d.permissions.encryptedWrite)) {
          throw _att(GattStatus.writeNotPermitted.code);
        }
        if (value.length > 512) throw _att(GattStatus.invalidAttributeLength.code);
        if (d.permissions.encryptedWrite && !p.bonded) {
          throw _att(GattStatus.insufficientAuthentication.code);
        }
        d.value = Uint8List.fromList(value);
      });

  Future<void> _writeCccd(VirtualPeripheral p, VirtualCharacteristic c, SubscribeMode? mode) async {
    await _peerRequest(p);
    if (mode == SubscribeMode.notify && !c.properties.notify ||
        mode == SubscribeMode.indicate && !c.properties.indicate) {
      throw _att(0xfd); // CCCD improperly configured
    }
    final before = c._subscription;
    c._subscription = mode;
    try {
      await c.onCccdWrite?.call(mode);
    } on VirtualAttError catch (e) {
      c._subscription = before;
      throw _att(e.status.code);
    }
  }

  @override
  Future<void> setNotifyMode(String deviceId, int characteristicHandle, PlatformNotifyMode mode) =>
      _onLink('setNotifyMode', deviceId, [characteristicHandle, mode], (link) {
        final c = _attribute<VirtualCharacteristic>(link, characteristicHandle);
        if (!c.properties.notify && !c.properties.indicate) {
          throw _error(PlatformErrorCode.notFound, 'characteristic has no CCCD');
        }
        var m = switch (mode) {
          PlatformNotifyMode.off => null,
          PlatformNotifyMode.notify => SubscribeMode.notify,
          PlatformNotifyMode.indicate => SubscribeMode.indicate,
        };
        // CoreBluetooth's setNotifyValue picks notify whenever the characteristic supports it.
        if (_ios && m != null) {
          m = c.properties.notify ? SubscribeMode.notify : SubscribeMode.indicate;
        }
        return _writeCccd(link.peripheral, c, m);
      });

  @override
  Future<void> beginReliableWrite(String deviceId) =>
      _onLink('beginReliableWrite', deviceId, const [], (link) {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        link.reliable = [];
      });

  @override
  Future<void> executeReliableWrite(String deviceId) =>
      _onLink('executeReliableWrite', deviceId, const [], (link) async {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        final writes = link.reliable;
        link.reliable = null;
        if (writes == null) {
          throw _error(PlatformErrorCode.gattError, 'no reliable write', nativeDomain: 'gattStack');
        }
        for (final (c, value) in writes) {
          await _applyWrite(c, value, true);
        }
      });

  @override
  Future<void> abortReliableWrite(String deviceId) =>
      _onLink('abortReliableWrite', deviceId, const [], (link) {
        if (!_has('reliableWrite')) throw _notSupported('reliableWrite');
        link.reliable = null;
      });

  // ---------------------------------------------------------------------------------------------
  // Link.

  void _setMtu(_Link link, int mtu) {
    if (mtu == link.mtu) return;
    link.mtu = mtu;
    _gatt.add(
      PlatformGattEvent(
        deviceId: link.peripheral.id.value,
        kind: PlatformGattEventKind.mtuChanged,
        mtu: mtu,
      ),
    );
  }

  @override
  Future<int> getMtu(String deviceId) => _onLink('getMtu', deviceId, const [], (l) => l.mtu);

  @override
  Future<int> maxWriteLength(String deviceId, PlatformWriteType type) =>
      _onLink('maxWriteLength', deviceId, [type], (link) {
        return type == PlatformWriteType.withoutResponse ? link.mtu - 3 : 512;
      });

  @override
  Future<int> requestMtu(String deviceId, int desired) =>
      _onLink('requestMtu', deviceId, [desired], (link) {
        final peer = min(profile.osMaxMtu, link.peripheral.maxMtu);
        final mtu = switch (profile.mtuBehaviour) {
          FakeMtuBehaviour.perRequest => max(23, min(desired, peer)),
          FakeMtuBehaviour.android34Once => link.mtuExchanged ? link.mtu : max(23, min(517, peer)),
          FakeMtuBehaviour.iosAutomatic => link.mtu,
        };
        link.mtuExchanged = true;
        _setMtu(link, mtu);
        return mtu;
      });

  @override
  Future<int> readRssi(String deviceId) => _onLink('readRssi', deviceId, const [], (link) {
    if (!_has('connectionRssi')) throw _notSupported('readRssi');
    return link.peripheral.rssi;
  });

  @override
  Future<void> requestConnectionPriority(String deviceId, PlatformConnectionPriority priority) =>
      _onLink('requestConnectionPriority', deviceId, [priority], (_) {
        if (!_has('connectionPriority')) throw _notSupported('requestConnectionPriority');
      });

  void _requirePhy() {
    if (_ios || _api < 26) throw _notSupported('PHY');
  }

  @override
  Future<PlatformPhyInfo> setPreferredPhy(
    String deviceId,
    List<PlatformPhy> tx,
    List<PlatformPhy> rx,
    PlatformCodedPhyOption coded,
  ) => _onLink('setPreferredPhy', deviceId, [tx, rx, coded], (link) {
    _requirePhy();
    PlatformPhy pick(List<PlatformPhy> wanted) {
      if (wanted.contains(PlatformPhy.le2M) && _has('phy2M')) return PlatformPhy.le2M;
      if (wanted.contains(PlatformPhy.leCoded) && _has('phyCoded')) return PlatformPhy.leCoded;
      return PlatformPhy.le1M;
    }

    return link.phy = PlatformPhyInfo(tx: pick(tx), rx: pick(rx));
  });

  @override
  Future<PlatformPhyInfo> readPhy(String deviceId) =>
      _onLink('readPhy', deviceId, const [], (link) {
        _requirePhy();
        return link.phy;
      });

  // ---------------------------------------------------------------------------------------------
  // Security.

  void _bondEvent(String deviceId, PlatformBondState state) => _gatt.add(
    PlatformGattEvent(
      deviceId: deviceId,
      kind: PlatformGattEventKind.bondStateChanged,
      bondState: state,
    ),
  );

  @override
  Future<PlatformBondState> getBondState(String deviceId) =>
      _run('getBondState', [deviceId], deviceId: deviceId, () {
        if (!_has('bondStateKnown')) return PlatformBondState.unknown;
        final p = _peripherals[deviceId];
        if (p == null) return PlatformBondState.none;
        if (p.bonded) return PlatformBondState.bonded;
        return p._bonding ? PlatformBondState.bonding : PlatformBondState.none;
      });

  @override
  Future<PlatformBondState> createBond(String deviceId) =>
      _run('createBond', [deviceId], deviceId: deviceId, () {
        if (!_has('bond')) throw _notSupported('createBond');
        final p = _peripherals[deviceId];
        if (p == null) throw _error(PlatformErrorCode.notFound, 'unknown device $deviceId');
        if (p.bonded) return PlatformBondState.bonded;
        if (p._bonding) return PlatformBondState.bonding;
        p._bonding = true;
        _bondEvent(deviceId, PlatformBondState.bonding);
        final outcome = p.bondOutcome;
        if (outcome != FakeBondOutcome.noAnswer) {
          _timer(Duration.zero, () {
            p._bonding = false;
            p.bonded = outcome == FakeBondOutcome.bonded;
            _bondEvent(deviceId, p.bonded ? PlatformBondState.bonded : PlatformBondState.none);
          });
        }
        return PlatformBondState.bonding;
      });

  @override
  Future<void> removeBond(String deviceId) =>
      _run('removeBond', [deviceId], deviceId: deviceId, () {
        if (!_has('removeBond')) throw _notSupported('removeBond');
        final p = _peripherals[deviceId];
        if (p == null || !p.bonded) return;
        p.bonded = false;
        _bondEvent(deviceId, PlatformBondState.none);
      });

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
