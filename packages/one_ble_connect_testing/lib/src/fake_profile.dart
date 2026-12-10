import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// How a profile negotiates the ATT MTU.
enum FakeMtuBehaviour {
  /// Android < 34: requestMtu(d) negotiates min(d, osMaxMtu, peer maxMtu).
  perRequest,

  /// Android 34+: 517 (capped by osMaxMtu and the peer) on the first request; later requests return
  /// the current MTU (B-MTU-1).
  android34Once,

  /// iOS: min(osMaxMtu, peer maxMtu) right after connect; maxWriteLength(withoutResponse) = mtu − 3;
  /// no exchange on requestMtu.
  iosAutomatic,
}

/// How the OS reacts to too many scan starts (a 6th start within 30 s).
enum FakeScanThrottle {
  /// No throttle (iOS).
  none,

  /// Android default: the start succeeds but reports nothing.
  silent,

  /// The start fails later with SCAN_FAILED_SCANNING_TOO_FREQUENTLY (scan domain, 6).
  error,
}

enum _Kind { boolean, integer, nullableInt, uuidSet }

// Every api.md §2.1 field with its type.
const Map<String, _Kind> _types = {
  'central': _Kind.boolean,
  'peripheral': _Kind.boolean,
  'requestEnable': _Kind.boolean,
  'scan': _Kind.boolean,
  'scanModeHonoured': _Kind.boolean,
  'scanFilterAddress': _Kind.boolean,
  'extendedAdvertisingScan': _Kind.boolean,
  'codedPhyScan': _Kind.boolean,
  'legacyOnlyScan': _Kind.boolean,
  'rawAdvertisementBytes': _Kind.boolean,
  'backgroundScan': _Kind.boolean,
  'backgroundScanRequiresServiceFilter': _Kind.boolean,
  'foregroundScanPausesInBackground': _Kind.boolean,
  'maxConnections': _Kind.nullableInt,
  'systemAutoReconnect': _Kind.boolean,
  'connectionPriority': _Kind.boolean,
  'phy2M': _Kind.boolean,
  'phyCoded': _Kind.boolean,
  'mtuRequest': _Kind.boolean,
  'connectionRssi': _Kind.boolean,
  'reliableWrite': _Kind.boolean,
  'servicesChangedEvent': _Kind.boolean,
  'subscribeModeChoice': _Kind.boolean,
  'bond': _Kind.boolean,
  'removeBond': _Kind.boolean,
  'bondedDeviceList': _Kind.boolean,
  'bondStateKnown': _Kind.boolean,
  'l2capClient': _Kind.boolean,
  'l2capServer': _Kind.boolean,
  'systemConnectedDevices': _Kind.boolean,
  'systemConnectionEvents': _Kind.boolean,
  'stateRestoration': _Kind.boolean,
  'foregroundService': _Kind.boolean,
  'accessoryPicker': _Kind.boolean,
  'gattServer': _Kind.boolean,
  'serverDescriptorTypes': _Kind.uuidSet,
  'centralConnectionEvents': _Kind.boolean,
  'indicationConfirmation': _Kind.boolean,
  'advertising': _Kind.boolean,
  'advertiseManufacturerData': _Kind.boolean,
  'advertiseServiceData': _Kind.boolean,
  'advertiseScanResponse': _Kind.boolean,
  'advertiseConnectableChoice': _Kind.boolean,
  'advertiseDiscoverableChoice': _Kind.boolean,
  'advertiseIntervalChoice': _Kind.boolean,
  'advertiseTxPowerChoice': _Kind.boolean,
  'extendedAdvertising': _Kind.boolean,
  'periodicAdvertising': _Kind.boolean,
  'maxAdvertisingSets': _Kind.nullableInt,
  'maxLegacyAdvertisingPayloadBytes': _Kind.integer,
  'maxScanResponseNameBytes': _Kind.nullableInt,
  'maxExtendedAdvertisingDataBytes': _Kind.nullableInt,
};

/// The api.md §2.1 capability names, in table order.
List<String> get capabilityNames => _types.keys.toList();

// platform/android.md §7 (hardware-dependent values assume a Bluetooth 5 controller).
Map<String, Object?> _android(int api) => {
  'central': true,
  'peripheral': true,
  'requestEnable': true,
  'scan': true,
  'scanModeHonoured': true,
  'scanFilterAddress': true,
  'extendedAdvertisingScan': api >= 26,
  'codedPhyScan': api >= 26,
  'legacyOnlyScan': api >= 26,
  'rawAdvertisementBytes': true,
  'backgroundScan': api >= 26,
  'backgroundScanRequiresServiceFilter': false,
  'foregroundScanPausesInBackground': false,
  'maxConnections': null,
  'systemAutoReconnect': true,
  'connectionPriority': true,
  'phy2M': api >= 26,
  'phyCoded': api >= 26,
  'mtuRequest': true,
  'connectionRssi': true,
  'reliableWrite': true,
  'servicesChangedEvent': api >= 31,
  'subscribeModeChoice': true,
  'bond': true,
  'removeBond': api >= 36,
  'bondedDeviceList': true,
  'bondStateKnown': true,
  'l2capClient': api >= 29,
  'l2capServer': api >= 29,
  'systemConnectedDevices': true,
  'systemConnectionEvents': api >= 31,
  'stateRestoration': false,
  'foregroundService': true,
  'accessoryPicker': api >= 26,
  'gattServer': true,
  'serverDescriptorTypes': null,
  'centralConnectionEvents': true,
  'indicationConfirmation': true,
  'advertising': true,
  'advertiseManufacturerData': true,
  'advertiseServiceData': true,
  'advertiseScanResponse': true,
  'advertiseConnectableChoice': true,
  'advertiseDiscoverableChoice': api >= 34,
  'advertiseIntervalChoice': true,
  'advertiseTxPowerChoice': true,
  'extendedAdvertising': api >= 26,
  'periodicAdvertising': api >= 26,
  'maxAdvertisingSets': null,
  'maxLegacyAdvertisingPayloadBytes': 28,
  'maxScanResponseNameBytes': null,
  'maxExtendedAdvertisingDataBytes': api >= 26 ? 1650 : null,
};

// platform/ios.md §7.
Map<String, Object?> _ios(int major) => {
  'central': true,
  'peripheral': true,
  'requestEnable': false,
  'scan': true,
  'scanModeHonoured': false,
  'scanFilterAddress': false,
  'extendedAdvertisingScan': true,
  'codedPhyScan': false,
  'legacyOnlyScan': false,
  'rawAdvertisementBytes': false,
  'backgroundScan': true,
  'backgroundScanRequiresServiceFilter': true,
  'foregroundScanPausesInBackground': true,
  'maxConnections': null,
  'systemAutoReconnect': major >= 17,
  'connectionPriority': false,
  'phy2M': false,
  'phyCoded': false,
  'mtuRequest': false,
  'connectionRssi': true,
  'reliableWrite': false,
  'servicesChangedEvent': true,
  'subscribeModeChoice': false,
  'bond': false,
  'removeBond': false,
  'bondedDeviceList': false,
  'bondStateKnown': false,
  'l2capClient': true,
  'l2capServer': true,
  'systemConnectedDevices': true,
  'systemConnectionEvents': true,
  'stateRestoration': true,
  'foregroundService': false,
  'accessoryPicker': major >= 18,
  'gattServer': true,
  'serverDescriptorTypes': {BleUuid.short(0x2901), BleUuid.short(0x2904)},
  'centralConnectionEvents': false,
  'indicationConfirmation': false,
  'advertising': true,
  'advertiseManufacturerData': false,
  'advertiseServiceData': false,
  'advertiseScanResponse': false,
  'advertiseConnectableChoice': false,
  'advertiseDiscoverableChoice': false,
  'advertiseIntervalChoice': false,
  'advertiseTxPowerChoice': false,
  'extendedAdvertising': false,
  'periodicAdvertising': false,
  'maxAdvertisingSets': 1,
  'maxLegacyAdvertisingPayloadBytes': 28,
  'maxScanResponseNameBytes': 10,
  'maxExtendedAdvertisingDataBytes': null,
};

/// Capabilities (api.md §2.1) plus the OS behaviours the fake reproduces for one platform version.
final class FakeProfile {
  FakeProfile._({
    required this.androidApi,
    required this.iosVersion,
    required Map<String, Object?> capabilities,
    required this.mtuBehaviour,
    required this.osMaxMtu,
    required this.nativeScanThrottle,
    required this.readCompletesWithNotification,
  }) : _capabilities = Map.unmodifiable(capabilities);

  factory FakeProfile._android(int api) => FakeProfile._(
    androidApi: api,
    iosVersion: null,
    capabilities: _android(api),
    mtuBehaviour: api >= 34 ? FakeMtuBehaviour.android34Once : FakeMtuBehaviour.perRequest,
    osMaxMtu: 517,
    nativeScanThrottle: FakeScanThrottle.silent,
    readCompletesWithNotification: false,
  );

  factory FakeProfile._ios(int major) => FakeProfile._(
    androidApi: null,
    iosVersion: '$major.0',
    capabilities: _ios(major),
    mtuBehaviour: FakeMtuBehaviour.iosAutomatic,
    osMaxMtu: 185,
    nativeScanThrottle: FakeScanThrottle.none,
    readCompletesWithNotification: false,
  );

  /// Android 7.0 (API 24), the floor.
  static final FakeProfile android24 = FakeProfile._android(24);

  /// Android 11 (API 30): last version with location-based scan permissions.
  static final FakeProfile android30 = FakeProfile._android(30);

  /// Android 12 (API 31): BLUETOOTH_SCAN / CONNECT / ADVERTISE.
  static final FakeProfile android31 = FakeProfile._android(31);

  /// Android 13 (API 33).
  static final FakeProfile android33 = FakeProfile._android(33);

  /// Android 14 (API 34): MTU 517 once. The default profile.
  static final FakeProfile android34 = FakeProfile._android(34);

  /// Android 16 (API 36): removeBond.
  static final FakeProfile android36 = FakeProfile._android(36);

  /// iOS 13.
  static final FakeProfile ios13 = FakeProfile._ios(13);

  /// iOS 17: system auto-reconnect.
  static final FakeProfile ios17 = FakeProfile._ios(17);

  /// iOS 18: accessory picker.
  static final FakeProfile ios18 = FakeProfile._ios(18);

  final Map<String, Object?> _capabilities;

  /// Android API level; null on iOS.
  final int? androidApi;

  /// iOS version ("18.0"); null on Android.
  final String? iosVersion;

  /// Whether this is an Android profile.
  bool get isAndroid => androidApi != null;

  /// Whether this is an iOS profile.
  bool get isIos => iosVersion != null;

  /// "android 34" / "ios 18.0", as PlatformCapabilities.osVersion.
  String get osVersion => isAndroid ? 'android $androidApi' : 'ios $iosVersion';

  /// How requestMtu behaves.
  final FakeMtuBehaviour mtuBehaviour;

  /// The MTU this OS version offers.
  final int osMaxMtu;

  /// How the OS reacts to too many scan starts.
  final FakeScanThrottle nativeScanThrottle;

  /// iOS read/notification race (B-GR-2), opt-in so tests stay deterministic.
  final bool readCompletesWithNotification;

  /// The value of the §2.1 capability [name]; an unknown name → [ArgumentError].
  Object? capability(String name) {
    if (!_types.containsKey(name)) throw ArgumentError.value(name, 'name', 'not a capability');
    return _capabilities[name];
  }

  /// A copy with some capabilities or behaviours changed. [capabilities] keys are §2.1 field
  /// names, values of the §2.1 type (`bool`, `int`, `int?`, `Set<BleUuid>?`); an unknown key or a wrong
  /// type → [ArgumentError].
  FakeProfile copyWith({
    Map<String, Object?> capabilities = const {},
    FakeMtuBehaviour? mtuBehaviour,
    int? osMaxMtu,
    FakeScanThrottle? nativeScanThrottle,
    bool? readCompletesWithNotification,
  }) {
    for (final MapEntry(:key, :value) in capabilities.entries) {
      final kind = _types[key];
      if (kind == null) throw ArgumentError.value(key, 'capabilities', 'not a capability');
      final ok = switch (kind) {
        _Kind.boolean => value is bool,
        _Kind.integer => value is int,
        _Kind.nullableInt => value == null || value is int,
        _Kind.uuidSet => value == null || value is Set<BleUuid>,
      };
      if (!ok) throw ArgumentError.value(value, key, 'wrong type for this capability');
    }
    return FakeProfile._(
      androidApi: androidApi,
      iosVersion: iosVersion,
      capabilities: {..._capabilities, ...capabilities},
      mtuBehaviour: mtuBehaviour ?? this.mtuBehaviour,
      osMaxMtu: osMaxMtu ?? this.osMaxMtu,
      nativeScanThrottle: nativeScanThrottle ?? this.nativeScanThrottle,
      readCompletesWithNotification:
          readCompletesWithNotification ?? this.readCompletesWithNotification,
    );
  }
}

/// Internal: whether [p] has the §2.1 boolean capability [name].
bool profileHas(FakeProfile p, String name) => p.capability(name)! as bool;

/// Internal: the bridge shape of [p]'s capabilities (the fields the bridge carries).
PlatformCapabilities platformCapabilities(FakeProfile p) {
  bool f(String name) => profileHas(p, name);
  return PlatformCapabilities(
    osVersion: p.osVersion,
    central: f('central'),
    peripheral: f('peripheral'),
    requestEnable: f('requestEnable'),
    scan: f('scan'),
    scanModeHonoured: f('scanModeHonoured'),
    scanFilterAddress: f('scanFilterAddress'),
    extendedAdvertisingScan: f('extendedAdvertisingScan'),
    codedPhyScan: f('codedPhyScan'),
    legacyOnlyScan: f('legacyOnlyScan'),
    rawAdvertisementBytes: f('rawAdvertisementBytes'),
    foregroundScanPausesInBackground: f('foregroundScanPausesInBackground'),
    maxConnections: p.capability('maxConnections') as int?,
    systemAutoReconnect: f('systemAutoReconnect'),
    connectionPriority: f('connectionPriority'),
    phy2M: f('phy2M'),
    phyCoded: f('phyCoded'),
    mtuRequest: f('mtuRequest'),
    connectionRssi: f('connectionRssi'),
    reliableWrite: f('reliableWrite'),
    servicesChangedEvent: f('servicesChangedEvent'),
    subscribeModeChoice: f('subscribeModeChoice'),
    bond: f('bond'),
    removeBond: f('removeBond'),
    bondedDeviceList: f('bondedDeviceList'),
    bondStateKnown: f('bondStateKnown'),
    systemConnectedDevices: f('systemConnectedDevices'),
    systemConnectionEvents: f('systemConnectionEvents'),
  );
}
