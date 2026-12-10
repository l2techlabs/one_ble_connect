part of 'fake.dart';

final BleUuid _cccdUuid = BleUuid.short(0x2902);

/// What `createBond` does with a [VirtualPeripheral] (its `bondOutcome`).
enum FakeBondOutcome {
  /// bonding → bonded; `bonded` becomes true.
  bonded,

  /// bonding → none (core: BleGattError(isSecurity, insufficientAuthentication)).
  fallsBackToNone,

  /// bonding, then nothing (core: BleTimeout(bond)).
  noAnswer,
}

/// What the virtual peripheral advertises. Reuses [AdvertiseData] for both parts.
///
/// Reported scan results merge both parts (the conformance scans are active). rawBytes =
/// encodeAdvertisingData(advertising part) followed by encodeAdvertisingData(scan response part, no
/// flags), where the profile has rawAdvertisementBytes; else null.
final class VirtualAdvertisement {
  /// Creates an advertisement.
  const VirtualAdvertisement({
    this.advertisingData = const AdvertiseData(),
    this.scanResponse,
    this.solicitedServiceUuids = const [],
    this.txPowerLevel = 0,
    this.connectable = true,
    this.extended = false,
    this.primaryPhy = AdvertisementPhy.le1M,
    this.secondaryPhy = AdvertisementPhy.none,
    this.address,
    this.interval = const Duration(milliseconds: 100),
  });

  /// Advertising data; Flags 0x06 are prepended.
  final AdvertiseData advertisingData;

  /// Scan response, if any.
  final AdvertiseData? scanResponse;

  /// Solicited service UUIDs: in the scan response if there is one, else in the advertising data.
  final List<BleUuid> solicitedServiceUuids;

  /// Value of the tx power AD where `includeTxPower` is set.
  final int txPowerLevel;

  /// Connectable advertising.
  final bool connectable;

  /// Extended (not legacy) advertising.
  final bool extended;

  /// Primary PHY.
  final AdvertisementPhy primaryPhy;

  /// Secondary PHY.
  final AdvertisementPhy secondaryPhy;

  /// Public address, for ScanFilter.address (Android).
  final String? address;

  /// One scan report per interval while scanning.
  final Duration interval;
}

/// A service of a [VirtualPeripheral].
final class VirtualService {
  /// Creates a service.
  VirtualService({
    required this.uuid,
    this.primary = true,
    List<VirtualCharacteristic> characteristics = const [],
    List<VirtualService> included = const [],
  }) : characteristics = List.unmodifiable(characteristics),
       included = List.unmodifiable(included);

  /// Service UUID.
  final BleUuid uuid;

  /// Primary (true) or secondary service.
  final bool primary;

  /// Characteristics, in order.
  final List<VirtualCharacteristic> characteristics;

  /// Included services.
  final List<VirtualService> included;
}

/// A characteristic of a [VirtualService].
final class VirtualCharacteristic {
  /// Creates a characteristic; a CCCD is added when notify or indicate is set.
  VirtualCharacteristic({
    required this.uuid,
    required this.properties,
    this.permissions = const GattPermissions(read: true, write: true),
    List<int> value = const [],
    List<VirtualDescriptor> descriptors = const [],
    this.onRead,
    this.onWrite,
    this.onCccdWrite,
  }) : value = Uint8List.fromList(value),
       descriptors = List.unmodifiable([
         ...descriptors,
         if ((properties.notify || properties.indicate) &&
             !descriptors.any((d) => d.uuid == _cccdUuid))
           VirtualDescriptor(
             uuid: _cccdUuid,
             permissions: const GattPermissions(read: true, write: true),
           ),
       ]) {
    for (final d in this.descriptors) {
      d._owner = this;
    }
  }

  /// Characteristic UUID.
  final BleUuid uuid;

  /// Properties reported by discovery.
  final CharacteristicProperties properties;

  /// Access permissions.
  final GattPermissions permissions;

  /// Descriptors, in order (incl. the CCCD).
  final List<VirtualDescriptor> descriptors;

  /// Answers reads; default: returns [value]. Throw [VirtualAttError] to fail.
  final FutureOr<List<int>> Function()? onRead;

  /// Handles writes; default: stores into [value]. Throw [VirtualAttError] to fail.
  final FutureOr<void> Function(Uint8List value, bool withResponse)? onWrite;

  /// Called on CCCD writes: notify/indicate on enable, null on disable.
  final FutureOr<void> Function(SubscribeMode? mode)? onCccdWrite;

  /// Current value.
  Uint8List value;

  SubscribeMode? _subscription;
  VirtualPeripheral? _peripheral;

  /// Current CCCD state of the connected central.
  SubscribeMode? get subscription => _subscription;

  /// Sends [value] (default: [value]) as notification or indication per the CCCD; dropped when not
  /// subscribed. Called inside onCccdWrite, it reaches the core before the CCCD write completes.
  /// With readCompletesWithNotification, it also completes a pending read of this characteristic.
  void notify([List<int>? value]) {
    final p = _peripheral;
    if (_subscription == null || p == null) return;
    p._fake?._notify(p, this, Uint8List.fromList(value ?? this.value));
  }
}

/// A descriptor of a [VirtualCharacteristic].
final class VirtualDescriptor {
  /// Creates a descriptor.
  VirtualDescriptor({
    required this.uuid,
    this.permissions = const GattPermissions(read: true),
    List<int> value = const [],
  }) : value = Uint8List.fromList(value);

  /// Descriptor UUID.
  final BleUuid uuid;

  /// Access permissions.
  final GattPermissions permissions;

  /// Current value (the CCCD reports the subscription instead).
  Uint8List value;

  VirtualCharacteristic? _owner;
}

/// Thrown from onRead / onWrite / onCccdWrite: the fake answers with this ATT error.
final class VirtualAttError implements Exception {
  /// Creates an error with [status].
  const VirtualAttError(this.status);

  /// The ATT status sent to the central.
  final GattStatus status;

  @override
  String toString() => 'VirtualAttError($status)';
}

/// A scripted remote device for the central role.
final class VirtualPeripheral {
  /// Creates a peripheral. `name` is the OS-cached GAP name.
  VirtualPeripheral({
    required this.id,
    this._name,
    this.rssi = -60,
    this._advertisement = const VirtualAdvertisement(),
    List<VirtualService> services = const [],
    this.maxMtu = 517,
  }) {
    _adopt(services);
  }

  /// OBC-CONF (conformance.md "Peer"), attribute for attribute, with its control point.
  factory VirtualPeripheral.conformancePeer({DeviceId id = const DeviceId('fake-obc-conf')}) =>
      _conformancePeer(id);

  /// Device id.
  final DeviceId id;
  final String? _name;

  /// Signal strength reported in scans and by readRssi.
  int rssi;

  /// Largest ATT MTU this peripheral accepts.
  int maxMtu;

  VirtualAdvertisement _advertisement;

  /// Used from the next scan report on.
  VirtualAdvertisement get advertisement => _advertisement;
  set advertisement(VirtualAdvertisement value) {
    _advertisement = value;
    _fake?._retryConnect(id.value);
  }

  /// Android bond record. bondedDevices() lists every added peripheral with bonded == true.
  bool bonded = false;

  /// What createBond does.
  FakeBondOutcome bondOutcome = FakeBondOutcome.bonded;

  FakeBle? _fake;
  bool _advertising = true;
  bool _systemConnected = false;
  bool _bonding = false;
  List<VirtualService> _services = const [];

  // Control-point state (conformance peer): applied to the next ATT request / connection.
  int? _rejectNext;
  Duration? _delayNext;
  bool _notifyDuringNextRead = false;
  int _rejectConnections = 0;

  /// false → not reported by scans; connect(id) stays pending until the core's timeout or
  /// cancelConnect. Same for a removed or never-added id, and for a non-connectable advertisement.
  bool get advertising => _advertising;
  set advertising(bool value) {
    _advertising = value;
    if (value) _fake?._retryConnect(id.value);
  }

  /// Connected to the OS by "another app": listed by systemConnectedDevices (iOS: only when one of
  /// its services is in withServices); a change emits a system connection event where the profile
  /// supports them.
  bool get systemConnected => _systemConnected;
  set systemConnected(bool value) {
    if (value == _systemConnected) return;
    _systemConnected = value;
    _fake?._systemConnectionChanged(this);
  }

  /// Whether the fake holds a link to this peripheral.
  bool get connected => _fake?._links[id.value] != null;

  /// The GATT database.
  List<VirtualService> get services => _services;

  /// Replaces the database; when connected, emits services changed where the profile has
  /// servicesChangedEvent (handles of removed attributes then fail notFound).
  void setServices(List<VirtualService> services) {
    _adopt(services);
    _fake?._servicesChanged(this);
  }

  void _adopt(List<VirtualService> services) {
    _services = List.unmodifiable(services);
    void visit(VirtualService s) {
      for (final c in s.characteristics) {
        c._peripheral = this;
      }
      s.included.forEach(visit);
    }

    _services.forEach(visit);
  }

  /// First characteristic [uuid] in the [serviceIndex]th service [service]; StateError if missing.
  VirtualCharacteristic characteristic(
    BleUuid service,
    BleUuid uuid, {
    int serviceIndex = 0,
    int index = 0,
  }) {
    final s = _services.where((s) => s.uuid == service).elementAtOrNull(serviceIndex);
    final c = s?.characteristics.where((c) => c.uuid == uuid).elementAtOrNull(index);
    if (c == null) throw StateError('No characteristic $uuid[$index] in $service[$serviceIndex]');
    return c;
  }

  /// Peer-initiated drop with this HCI reason (nativeCode of the disconnected event).
  void disconnect({int reason = 0x13}) => _fake?._dropLink(id.value, reason);
}
