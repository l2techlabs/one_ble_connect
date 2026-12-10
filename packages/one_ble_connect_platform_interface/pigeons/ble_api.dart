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
  PlatformErrorDetails({
    required this.code,
    this.nativeCode,
    this.nativeName,
    this.nativeDomain,
    this.permissions,
  });
  PlatformErrorCode code;

  /// Namespace of [nativeCode]: Android "gatt" (an ATT error from the remote device), "gattStack"
  /// (a BluetoothGatt stack status; native classifies busy / resource cases into the matching [code]
  /// itself and reports stack authentication/encryption failures as "gatt" with ATT 0x05/0x0F and
  /// the stack constant in [nativeName]), "scan" (SCAN_FAILED_*),
  /// "advertise" (ADVERTISE_FAILED_*), "status" (BluetoothStatusCodes), "bond", "exception";
  /// iOS "CBErrorDomain", "CBATTErrorDomain", "NSError". Codes overlap across domains.
  String? nativeDomain;

  /// For permissionDenied: the missing permissions by native name, or "LOCATION_SERVICES"
  /// (behavior.md B-AD-6).
  List<String>? permissions;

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

/// What this device and OS can do (api.md §2.1). Null = the platform does not report it.
/// Peripheral-role fields are added in T-201b, L2CAP/background/accessory fields in T-201c.
class PlatformCapabilities {
  PlatformCapabilities({
    required this.osVersion,
    required this.central,
    required this.peripheral,
    required this.requestEnable,
    required this.scan,
    required this.scanModeHonoured,
    required this.scanFilterAddress,
    required this.extendedAdvertisingScan,
    required this.codedPhyScan,
    required this.legacyOnlyScan,
    required this.rawAdvertisementBytes,
    required this.foregroundScanPausesInBackground,
    required this.systemAutoReconnect,
    required this.connectionPriority,
    required this.phy2M,
    required this.phyCoded,
    required this.mtuRequest,
    required this.connectionRssi,
    required this.reliableWrite,
    required this.servicesChangedEvent,
    required this.subscribeModeChoice,
    required this.bond,
    required this.removeBond,
    required this.bondedDeviceList,
    required this.bondStateKnown,
    required this.systemConnectedDevices,
    required this.systemConnectionEvents,
    this.maxConnections,
  });

  /// `<platform> <version>`, e.g. "android 34" / "ios 18.2": for logs and conformance capability
  /// profiles. The core uses the platform word for platform-specific core behaviour (the Android
  /// scan throttle guard, the iOS empty-`withServices` check of systemConnectedDevices).
  String osVersion;
  bool central;
  bool peripheral;
  bool requestEnable;
  bool scan;
  bool scanModeHonoured;
  bool scanFilterAddress;
  bool extendedAdvertisingScan;
  bool codedPhyScan;
  bool legacyOnlyScan;
  bool rawAdvertisementBytes;
  bool foregroundScanPausesInBackground;
  int? maxConnections;
  bool systemAutoReconnect;
  bool connectionPriority;
  bool phy2M;
  bool phyCoded;
  bool mtuRequest;
  bool connectionRssi;
  bool reliableWrite;
  bool servicesChangedEvent;
  bool subscribeModeChoice;
  bool bond;
  bool removeBond;
  bool bondedDeviceList;
  bool bondStateKnown;
  bool systemConnectedDevices;
  bool systemConnectionEvents;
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

  /// Not sent by the core (always null); name filtering is Dart-side, because the core compares the
  /// local name, else the OS-cached name, and a native name filter may compare only one of them.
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
  PlatformScanEvent({required this.scanId, this.result, this.error});

  /// The id given to startScan; events of an earlier scan are ignored by the core.
  int scanId;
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
// GATT database. Handles are assigned by the native plugin on both platforms: one monotonic counter
// per connection, never reused while the connection lives, so a handle from an earlier discovery
// fails with notFound instead of reaching a new attribute. (Android descriptors have no public
// instance id and characteristic instance ids are not documented as unique across services, so
// OS ids are not used.) After a services-changed event the next discovery issues new handles for
// every attribute (as Android rediscovery yields new objects); every earlier handle then fails with
// notFound. The core maps logical handles onto them (api.md §4.1).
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
// Host API (Dart → native). Every method is @async so native can answer from its own serial queue
// (CoreBluetooth / binder callbacks) without blocking the platform main thread.
// ---------------------------------------------------------------------------------------------

@HostApi()
abstract class BleHostApi {
  /// Called first by every new Dart isolate (also after hot restart). Native closes every scan,
  /// connection, pending connect and subscription it opened before, then completes (B-LC-3).
  /// Creates no OS Bluetooth manager (B-LC-2); on iOS the manager is created by
  /// `requestPermissions`, which the core calls when it needs the radio state and it is unknown.
  @async
  void initialize();

  // Adapter and permissions.
  @async
  PlatformAdapterState getAdapterState();
  @async
  PlatformCapabilities getCapabilities();
  @async
  PlatformPermissionStatus checkPermissions(List<PlatformRole> roles, bool scanForLocation);
  @async
  PlatformPermissionStatus requestPermissions(List<PlatformRole> roles, bool scanForLocation);
  @async
  bool requestEnable();
  @async
  void openSettings(PlatformSettingsPage page);

  /// Minimum level of the records native sends on nativeLogs: 0 trace, 1 debug, 2 info,
  /// 3 warning, 4 error, 5 off (BleLogLevel.index). The core sends it after initialize and on
  /// every change of BleAdapter.logLevel.
  @async
  void setNativeLogLevel(int level);

  // Scanning. Results arrive on the scanEvents stream.
  /// Completes when the OS accepted the start request. Later failures (e.g. Android onScanFailed)
  /// arrive as a PlatformScanEvent with [scanId] and an error.
  @async
  void startScan(int scanId, List<PlatformScanFilter> filters, PlatformScanSettings settings);
  @async
  void stopScan();

  // System devices.
  @async
  List<PlatformDevice> systemConnectedDevices(List<String> serviceUuids);
  @async
  List<PlatformDevice> bondedDevices();
  @async
  List<PlatformDevice> knownDevices(List<String> deviceIds);

  /// Registers for OS connect / disconnect events of devices that offer one of [serviceUuids] or
  /// have one of [deviceIds]; events arrive on systemConnectionEvents. Android ignores
  /// [serviceUuids] (CDM events are per associated device); with [deviceIds] empty it reports
  /// every CDM-associated device of the app. The core has one filter at a time
  /// (B-CN-11): it never calls start while registered (it stops first), and calls start and stop
  /// one at a time. When the radio goes off, native may drop the registration (iOS does); the core
  /// then calls stopSystemConnectionEvents best-effort without waiting, so stop must succeed (or
  /// fail harmlessly) when nothing is registered.
  @async
  void startSystemConnectionEvents(List<String> serviceUuids, List<String> deviceIds);
  @async
  void stopSystemConnectionEvents();

  // Connections. connect completes when the link is up. disconnect(id) while a connect(id) is pending
  // cancels the attempt: connect then fails with PlatformErrorCode.cancelled. disconnect is
  // idempotent. connectionEvents reports every state change, including `disconnected` after a failed
  // or cancelled connect (the core de-duplicates against the connect result). On a link drop the
  // `disconnected` connection event (with the native status) is delivered before the replies of
  // calls in flight on that link fail with PlatformErrorCode.disconnected (one serial queue).
  @async
  void connect(String deviceId, PlatformConnectOptions options);
  @async
  void disconnect(String deviceId);

  // GATT client. One call at a time per device (the core queues).
  @async
  List<PlatformService> discoverServices(String deviceId);

  /// iOS: a read and a notification share one OS callback (behavior.md B-GR-2). A value that
  /// completes a pending read on a notifying characteristic is also emitted as a notification.
  /// Native sends replies and events from one serial queue so their order is kept.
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
  @async
  int getMtu(String deviceId);
  @async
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
  @async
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
