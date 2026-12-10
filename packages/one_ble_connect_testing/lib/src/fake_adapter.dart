part of 'fake.dart';

/// Adapter, permissions, capabilities, scanning and system devices.
mixin _AdapterScan on _FakeState {
  // ---------------------------------------------------------------------------------------------
  // Adapter, permissions, capabilities.

  @override
  Future<void> initialize() => _run('initialize', const [], () {
    // A new Dart side: native closes everything it opened before (B-LC-3), without events.
    _stopScan();
    _systemFilter = null;
    for (final t in _peerTimers) {
      t.cancel();
    }
    _peerTimers.clear();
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

  @override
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

  @override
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

  @override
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

  @override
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
    late final Timer window;
    window = _timer(const Duration(seconds: 30), () {
      _recentScanStarts--;
      _throttleWindows.remove(window);
    });
    _throttleWindows.add(window);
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
    _lastReported.clear();
  }

  @override
  void _failScan(int scanId, PlatformErrorDetails error) {
    if (_scanId != scanId) return;
    _stopScan();
    _scan.add(PlatformScanEvent(scanId: scanId, error: error));
  }

  @override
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
    if (_ios && !settings.allowDuplicates) {
      if (identical(_lastReported[p.id.value], adv)) return;
      _lastReported[p.id.value] = adv;
    }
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
}
