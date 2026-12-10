// Pigeon schema for the one_ble_connect native bridge (ADR-0007).
// One schema, generating Dart (this package), Kotlin (android package) and Swift (darwin package).
// Regenerate with `tool/codegen`. The platform layer is thin and 1:1 with native calls; all logic
// (queueing, timeouts, filtering, retries) lives in the Dart core.
//
// T-201a: adapter, permissions, scan, system devices, connections, GATT client, link, security.
// T-201b adds the peripheral role; T-201c adds L2CAP, background and the accessory picker.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/pigeon/ble_api.g.dart',
    dartPackageName: 'one_ble_connect_platform_interface',
    kotlinOut:
        '../one_ble_connect_android/android/src/main/kotlin/com/l2techlabs/one_ble_connect/BleApi.g.kt',
    kotlinOptions: KotlinOptions(package: 'com.l2techlabs.one_ble_connect'),
    swiftOut:
        '../one_ble_connect_darwin/darwin/one_ble_connect_darwin/Sources/one_ble_connect_darwin/BleApi.g.swift',
    swiftOptions: SwiftOptions(),
    copyrightHeader: 'pigeons/copyright.txt',
  ),
)
// ---------------------------------------------------------------------------------------------
// Errors. Every native failure is a PlatformException whose `code` is one of PlatformErrorCode's
// names (e.g. "gattError"), `message` a description, and `details` a PlatformErrorDetails.
// The Dart core maps them to BleException subtypes (behavior.md B-ER-1).
// ---------------------------------------------------------------------------------------------
enum PlatformErrorCode {
  notSupported,
  permissionDenied,
  poweredOff,
  misconfigured,
  timeout,
  connectionFailed,
  disconnected,
  gattError,
  notFound,
  busy,
  scanThrottled,
  resourceExhausted,
  advertiseDataTooLarge,
  invalidArgument,
  cancelled,
  unknown,
}

class PlatformErrorDetails {
  PlatformErrorDetails({required this.code, this.nativeCode, this.nativeName});
  PlatformErrorCode code;

  /// Raw platform status (Android status / error int, CoreBluetooth CBError / CBATTError code).
  int? nativeCode;

  /// Platform constant name, e.g. "GATT_INSUFFICIENT_AUTHENTICATION", "CBATTErrorDomain 5".
  String? nativeName;
}

// ---------------------------------------------------------------------------------------------
// Adapter, permissions, capabilities.
// ---------------------------------------------------------------------------------------------

enum PlatformAdapterState {
  unknown,
  unsupported,
  unauthorized,
  poweredOff,
  turningOn,
  poweredOn,
  turningOff,
}

enum PlatformRole { central, peripheral }

enum PlatformReadiness {
  ready,
  permissionDenied,
  permissionPermanentlyDenied,
  poweredOff,
  locationServicesOff,
  unsupported,
  misconfigured,
}

enum PlatformPermissionState {
  granted,
  denied,
  permanentlyDenied,
  notRequired,
  restricted,
  notDetermined,
}

class PlatformPermissionStatus {
  PlatformPermissionStatus({required this.overall, required this.details, this.misconfiguration});
  PlatformReadiness overall;

  /// Native permission name → state, e.g. "BLUETOOTH_SCAN", "CBManagerAuthorization".
  Map<String, PlatformPermissionState> details;

  /// Human-readable fix when [overall] is misconfigured (missing manifest entry, Info.plist key,
  /// app target SDK < 31).
  String? misconfiguration;
}

enum PlatformSettingsPage { bluetooth, app, location }

/// Capabilities as name → value. Values are bool or int (null = platform does not report it).
/// Names are the BleCapabilities field names in docs/spec/api.md §2.1.
class PlatformCapabilities {
  PlatformCapabilities({required this.values, required this.osVersion});
  Map<String, Object?> values;

  /// "android 34" / "ios 18.2" — for logs and conformance capability profiles.
  String osVersion;
}

// ---------------------------------------------------------------------------------------------
// Scanning.
// ---------------------------------------------------------------------------------------------

/// One native filter. The core sends every filter; native applies what it can natively and the core
/// re-applies all of them in Dart (behavior.md B-SC-3), so results are identical either way.
class PlatformScanFilter {
  PlatformScanFilter({
    required this.serviceUuids,
    this.name,
    this.manufacturerId,
    this.manufacturerData,
    this.manufacturerDataMask,
    this.serviceDataUuid,
    this.serviceData,
    this.address,
  });
  List<String> serviceUuids;
  String? name;
  int? manufacturerId;
  Uint8List? manufacturerData;
  Uint8List? manufacturerDataMask;
  String? serviceDataUuid;
  Uint8List? serviceData;
  String? address;
}

enum PlatformScanMode { lowPower, balanced, lowLatency, opportunistic }

enum PlatformScanPhy { all, le1M, leCoded }

class PlatformScanSettings {
  PlatformScanSettings({
    required this.mode,
    required this.allowDuplicates,
    required this.legacyOnly,
    required this.phy,
  });
  PlatformScanMode mode;
  bool allowDuplicates;
  bool legacyOnly;
  PlatformScanPhy phy;
}

enum PlatformPhy { unknown, none, le1M, le2M, leCoded }

class PlatformScanResult {
  PlatformScanResult({
    required this.deviceId,
    required this.rssi,
    required this.timestampMicros,
    required this.serviceUuids,
    required this.solicitedServiceUuids,
    required this.manufacturerData,
    required this.serviceData,
    required this.primaryPhy,
    required this.secondaryPhy,
    this.name,
    this.localName,
    this.txPowerLevel,
    this.connectable,
    this.rawBytes,
  });
  String deviceId;
  String? name;
  int rssi;

  /// Microseconds since the Unix epoch.
  int timestampMicros;
  String? localName;
  List<String> serviceUuids;
  List<String> solicitedServiceUuids;
  Map<int, Uint8List> manufacturerData;
  Map<String, Uint8List> serviceData;
  int? txPowerLevel;
  bool? connectable;
  Uint8List? rawBytes;
  PlatformPhy primaryPhy;
  PlatformPhy secondaryPhy;
}

/// A scan stream event: a result, or the scan ended with an error (B-SC-6).
class PlatformScanEvent {
  PlatformScanEvent({this.result, this.error});
  PlatformScanResult? result;
  PlatformErrorDetails? error;
}

// ---------------------------------------------------------------------------------------------
// Devices and connections.
// ---------------------------------------------------------------------------------------------

class PlatformDevice {
  PlatformDevice({required this.deviceId, this.name});
  String deviceId;
  String? name;
}

class PlatformConnectOptions {
  PlatformConnectOptions({required this.autoConnect});

  /// Android autoConnect=true / iOS pending connect with auto-reconnect (ReconnectPolicy.system).
  bool autoConnect;
}

enum PlatformConnectionState { connecting, connected, disconnecting, disconnected }

class PlatformConnectionEvent {
  PlatformConnectionEvent({required this.deviceId, required this.state, this.error});
  String deviceId;
  PlatformConnectionState state;

  /// Set when a link was lost or failed (raw status in nativeCode).
  PlatformErrorDetails? error;
}

class PlatformSystemConnectionEvent {
  PlatformSystemConnectionEvent({required this.deviceId, required this.connected});
  String deviceId;
  bool connected;
}

// ---------------------------------------------------------------------------------------------
// GATT database. Handles are native, per connection and per discovery: Android instance ids,
// iOS indices assigned by the plugin. The core maps logical handles onto them (api.md §4.1).
// ---------------------------------------------------------------------------------------------

class PlatformDescriptor {
  PlatformDescriptor({required this.uuid, required this.handle});
  String uuid;
  int handle;
}

class PlatformCharacteristic {
  PlatformCharacteristic({
    required this.uuid,
    required this.handle,
    required this.properties,
    required this.descriptors,
  });
  String uuid;
  int handle;

  /// Bluetooth Core characteristic properties bitmask (0x01 broadcast … 0x80 extended).
  int properties;
  List<PlatformDescriptor> descriptors;
}

class PlatformService {
  PlatformService({
    required this.uuid,
    required this.handle,
    required this.isPrimary,
    required this.characteristics,
    required this.includedServiceHandles,
  });
  String uuid;
  int handle;
  bool isPrimary;
  List<PlatformCharacteristic> characteristics;
  List<int> includedServiceHandles;
}

enum PlatformWriteType { withResponse, withoutResponse }

enum PlatformNotifyMode { off, notify, indicate }

enum PlatformConnectionPriority { balanced, high, lowPower }

enum PlatformCodedPhyOption { noPreference, s2, s8 }

class PlatformPhyInfo {
  PlatformPhyInfo({required this.tx, required this.rx});
  PlatformPhy tx;
  PlatformPhy rx;
}

enum PlatformBondState { unknown, none, bonding, bonded }

/// Session-level events other than connection state.
enum PlatformGattEventKind { notification, mtuChanged, servicesChanged, bondStateChanged }

class PlatformGattEvent {
  PlatformGattEvent({
    required this.deviceId,
    required this.kind,
    this.characteristicHandle,
    this.value,
    this.mtu,
    this.bondState,
  });
  String deviceId;
  PlatformGattEventKind kind;
  int? characteristicHandle;
  Uint8List? value;
  int? mtu;
  PlatformBondState? bondState;
}

/// A log record produced natively (category "native.android" / "native.ios").
class PlatformLogRecord {
  PlatformLogRecord({required this.level, required this.message, this.deviceId});

  /// 0 trace, 1 debug, 2 info, 3 warning, 4 error.
  int level;
  String message;
  String? deviceId;
}

// ---------------------------------------------------------------------------------------------
// Host API (Dart → native).
// ---------------------------------------------------------------------------------------------

@HostApi()
abstract class BleHostApi {
  // Adapter and permissions.
  PlatformAdapterState getAdapterState();
  PlatformCapabilities getCapabilities();
  PlatformPermissionStatus checkPermissions(List<PlatformRole> roles, bool scanForLocation);
  @async
  PlatformPermissionStatus requestPermissions(List<PlatformRole> roles, bool scanForLocation);
  @async
  bool requestEnable();
  void openSettings(PlatformSettingsPage page);
  void setNativeLogLevel(int level);

  // Scanning. Results arrive on the scanEvents stream.
  @async
  void startScan(List<PlatformScanFilter> filters, PlatformScanSettings settings);
  @async
  void stopScan();

  // System devices.
  List<PlatformDevice> systemConnectedDevices(List<String> serviceUuids);
  List<PlatformDevice> bondedDevices();
  List<PlatformDevice> knownDevices(List<String> deviceIds);
  void startSystemConnectionEvents(List<String> serviceUuids, List<String> deviceIds);
  void stopSystemConnectionEvents();

  // Connections. connect completes when the link is up; state changes also arrive on
  // connectionEvents. cancelConnect/disconnect are idempotent.
  @async
  void connect(String deviceId, PlatformConnectOptions options);
  @async
  void disconnect(String deviceId);

  // GATT client. One call at a time per device (the core queues).
  @async
  List<PlatformService> discoverServices(String deviceId);
  @async
  Uint8List readCharacteristic(String deviceId, int characteristicHandle);

  /// withoutResponse completes when the OS accepted the packet (native waits for flow control).
  @async
  void writeCharacteristic(
    String deviceId,
    int characteristicHandle,
    Uint8List value,
    PlatformWriteType type,
  );
  @async
  Uint8List readDescriptor(String deviceId, int descriptorHandle);
  @async
  void writeDescriptor(String deviceId, int descriptorHandle, Uint8List value);

  /// Writes the CCCD (or calls setNotifyValue on iOS). Completes after the OS confirms.
  @async
  void setNotifyMode(String deviceId, int characteristicHandle, PlatformNotifyMode mode);
  @async
  void beginReliableWrite(String deviceId);
  @async
  void executeReliableWrite(String deviceId);
  @async
  void abortReliableWrite(String deviceId);

  // Link.
  int getMtu(String deviceId);
  int maxWriteLength(String deviceId, PlatformWriteType type);
  @async
  int requestMtu(String deviceId, int desired);
  @async
  int readRssi(String deviceId);
  @async
  void requestConnectionPriority(String deviceId, PlatformConnectionPriority priority);
  @async
  PlatformPhyInfo setPreferredPhy(
    String deviceId,
    List<PlatformPhy> tx,
    List<PlatformPhy> rx,
    PlatformCodedPhyOption coded,
  );
  @async
  PlatformPhyInfo readPhy(String deviceId);

  // Security.
  PlatformBondState getBondState(String deviceId);
  @async
  PlatformBondState createBond(String deviceId);
  @async
  void removeBond(String deviceId);
}

// ---------------------------------------------------------------------------------------------
// Event streams (native → Dart).
// ---------------------------------------------------------------------------------------------

@EventChannelApi()
abstract class BleEventApi {
  PlatformAdapterState adapterStates();
  PlatformScanEvent scanEvents();
  PlatformConnectionEvent connectionEvents();
  PlatformGattEvent gattEvents();
  PlatformSystemConnectionEvent systemConnectionEvents();
  PlatformLogRecord nativeLogs();
}
