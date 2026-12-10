# one_ble_connect — Public API specification

Status: **draft v2 for G1** · Task: T-103 · Inputs: PLAN.md §2 and Appendix A, `platform/android.md` (T-101),
`platform/ios.md` (T-102). Behaviour (ordering, timeouts, cancellation, disconnect) is in `behavior.md`.

This is the contract for `package:one_ble_connect`. **G1 approves §0–§9 and §11–§13.** The helpers
library and the testing package (§10) are specified in their Phase 2 task files.

**Notation.** Declarations only, no bodies. Unless shown otherwise, classes are `final` with private
constructors (apps never construct them) — except the `BleException` subtypes, which have public
`const` constructors so the testing package and app tests can create them. Getters are read-only, and every named parameter shown
without `required` has the default shown. Decisions for the maintainer are **[D-n]** (§13).

Changes from PLAN Appendix A: `prepare()` moved to `BleAdapter`; `scan(filters: [...])` takes a list;
`subscribe()` returns a `BleSubscription`; write requests use `respond()`/`fail()`.

---

## 0. Design rules

1. **Five singletons:** `BleAdapter` (radio, permissions, capabilities, logs), `BleCentral` (scan,
   connect), `BlePeripheral` (GATT server, advertising), `BleAccessories` (system device picker /
   pairing UI), `BleBackground` (background scan, restoration, Android foreground service).
   Work on a connected device happens on a `BleSession`.
2. **One API for all six platforms.** What a platform cannot do throws `BleNotSupported`, and
   `capabilities` reports it. **No silent no-ops**, except the closed list of *hints* in rule 6.
3. **Plain `Future` and `Stream`.** Streams are broadcast unless marked *single-subscription*.
   State streams (`states`, `isScanning`, `bondStates`) emit the current value first to each listener.
4. **Typed errors.** Every failure is a `BleException` (§11). Native exceptions never leak.
5. **Opaque device identity.** `DeviceId` is opaque; its format is platform-defined and may change.
   Apps store and compare it, never parse it.
6. **Hints (closed list — the only things that may be ignored silently):**
   H-1 `ScanOptions.mode` (iOS chooses its own duty cycle); H-2 the `desired` value of
   `requestMtu` (the OS negotiates; the call returns the real MTU); H-3 `ConnectOptions.requestMtu`
   (no request where the OS negotiates automatically); H-4 `requestConnectionPriority` on Android
   (accepted, the OS decides); H-5 *platform-scoped parameters*, ignored on other platforms:
   `AccessoryRequest.optionalServices` (Web only), `AccessoryRequest.displayName` (iOS only),
   `requestPermissions/prepare(scanForLocation)` (Android only), `openSettings(page: location)`
   (Android only; elsewhere opens the app page). `capabilities` reports whether H-1..H-4 are honoured. Everything else is a
   requirement and throws `BleNotSupported` when it cannot be met. **[D-5]**
7. **Bytes:** outputs are `Uint8List`; inputs accept `List<int>` and are copied.
8. **Per-session operation queue.** GATT operations on one session run one at a time, in order.
   Sessions are independent.
9. **API evolution [D-17].** `BleException` is `sealed` and its subtype list is frozen at 1.0: new
   failure kinds on new platforms map to an existing subtype with a new code. Enums are closed sets
   (each has `unknown` where a platform may not say). Value sets that can grow (`GattStatus`,
   `BleTimeoutOperation`) are classes with `const` instances, not enums.

---

## 1. Identifiers and UUIDs

```dart
extension type const DeviceId(String value) {}

final class BleUuid implements Comparable<BleUuid> {
  factory BleUuid.parse(String text);          // "180d", "0000180d-0000-1000-8000-00805f9b34fb", ...
  factory BleUuid.short(int value);             // 16/32-bit alias on the Bluetooth base UUID
  factory BleUuid.fromBytes(List<int> bytes);   // 2, 4 or 16 bytes, little-endian (as on air)
  String get value;                             // canonical lower-case 36-char form
  int? get shortValue;                          // alias if on the base UUID, else null
  Uint8List toBytes({bool shortest = true});
}
// SIG names live in the helpers library: extension BleUuidNames on BleUuid { String? get sigName; }
```

---

## 2. `BleAdapter`

```dart
final class BleAdapter {
  static BleAdapter get instance;

  Stream<AdapterState> get states;
  Future<AdapterState> get state;

  /// Computed once; refreshed each time the adapter reaches poweredOn.
  Future<BleCapabilities> capabilities();

  /// Never shows UI and never creates an iOS manager (uses the class-level authorization).
  Future<BlePermissionStatus> checkPermissions({Set<BleRole> roles = const {BleRole.central}});

  /// Android: runtime permission dialog. iOS: creates the manager, which triggers the one-time
  /// system prompt, and waits for the answer.
  Future<BlePermissionStatus> requestPermissions({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false, // Android: the app derives location from scans [D-2]
  });

  /// check → request → radio state. Returns a BleReadiness; never throws for expected states.
  Future<BleReadiness> prepare({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false,
  });

  /// Android: system "turn on Bluetooth" dialog; true if on afterwards.
  /// iOS/macOS: BleNotSupported. There is no enable()/disable(). [D-3]
  Future<bool> requestEnable();

  Future<void> openSettings({BleSettingsPage page = BleSettingsPage.bluetooth});

  Stream<BleLogRecord> get logs;
  BleLogLevel get logLevel;          // default warning
  set logLevel(BleLogLevel level);
}

enum BleRole { central, peripheral }
enum AdapterState { unknown, unsupported, unauthorized, poweredOff, turningOn, poweredOn, turningOff }
enum BleReadiness {
  ready, permissionDenied, permissionPermanentlyDenied, poweredOff,
  locationServicesOff, // Android 24–30 (and CDM): scans return nothing while location is off
  unsupported,
  misconfigured,       // missing Info.plist key / manifest entry / app target SDK < 31 [D-1]
}
enum BlePermissionState { granted, denied, permanentlyDenied, notRequired, restricted, notDetermined }
enum BleSettingsPage { bluetooth, app, location }

final class BlePermissionStatus {
  BleReadiness get overall;
  Map<String, BlePermissionState> get details; // native names, e.g. "BLUETOOTH_SCAN"
}
```

### 2.1 `BleCapabilities`

All fields are `bool` unless noted; `int?` is `null` when the platform does not report it.
Values per platform: `platform/android.md` §7, `platform/ios.md` §7.

| Group | Fields |
|---|---|
| Roles | `central`, `peripheral` |
| Adapter | `requestEnable` |
| Scan | `scan` (free scanning; false on Web → use `BleAccessories.pick`), `scanModeHonoured`, `scanFilterAddress`, `extendedAdvertisingScan`, `codedPhyScan`, `legacyOnlyScan`, `rawAdvertisementBytes`, `backgroundScan`, `backgroundScanRequiresServiceFilter`, `foregroundScanPausesInBackground` |
| Connection | `maxConnections` (int?), `systemAutoReconnect`, `connectionPriority`, `phy2M`, `phyCoded`, `mtuRequest`, `connectionRssi` |
| GATT | `reliableWrite`, `servicesChangedEvent`, `subscribeModeChoice` |
| Security | `bond`, `removeBond`, `bondedDeviceList`, `bondStateKnown` |
| L2CAP | `l2capClient`, `l2capServer` |
| System | `systemConnectedDevices`, `systemConnectionEvents`, `stateRestoration`, `foregroundService`, `accessoryPicker` |
| Peripheral | `gattServer`, `serverDescriptorTypes` (Set<BleUuid>?; null = any), `centralConnectionEvents`, `indicationConfirmation`, `advertising`, `advertiseManufacturerData`, `advertiseServiceData`, `advertiseScanResponse`, `advertiseConnectableChoice`, `advertiseDiscoverableChoice`, `advertiseIntervalChoice`, `advertiseTxPowerChoice`, `extendedAdvertising`, `periodicAdvertising`, `maxAdvertisingSets` (int?), `maxLegacyAdvertisingPayloadBytes` (int), `maxScanResponseNameBytes` (int?), `maxExtendedAdvertisingDataBytes` (int?) |

---

## 3. `BleCentral`

```dart
final class BleCentral {
  static BleCentral get instance;

  /// Single-subscription. One scan per app [D-18]. Cancelling the subscription stops the scan.
  Stream<ScanResult> scan({
    List<ScanFilter> filters = const [],    // OR across filters, AND inside one
    ScanOptions options = const ScanOptions(),
    Duration? timeout,                      // closes normally at timeout
  });

  Stream<bool> get isScanning;

  /// Connects, then (by default) requests MTU and discovers services [D-23]. The initial attempt
  /// always honours ConnectOptions.timeout; the reconnect policy only governs later reconnects.
  Future<BleSession> connect(DeviceId id, {ConnectOptions options = const ConnectOptions()});

  /// Aborts a pending connect(id), which fails with BleCancelled. No-op if none is pending.
  Future<void> cancelConnect(DeviceId id);

  List<BleSession> get sessions;

  /// Devices connected to the OS by any app. iOS requires non-empty [withServices]
  /// (empty → BleInvalidArgument).
  Future<List<BleDevice>> systemConnectedDevices({List<BleUuid> withServices = const []});

  /// Android: bonded LE devices. iOS/macOS: BleNotSupported.
  Future<List<BleDevice>> bondedDevices();

  /// Devices this app has seen before, without scanning.
  Future<List<BleDevice>> knownDevices(List<DeviceId> ids);

  /// OS connect/disconnect events for matching peers (iOS 13+; Android only for CDM-associated
  /// devices; else an error event BleNotSupported, then close). [D-14]
  Stream<SystemConnectionEvent> systemConnectionEvents({
    List<BleUuid> services = const [],
    List<DeviceId> ids = const [],
  });
}

final class ScanFilter {
  const ScanFilter({
    List<BleUuid> services = const [],
    String? name,                    // exact
    String? namePrefix,
    int? manufacturerId,
    List<int>? manufacturerData,     // prefix match on the payload after the company id
    List<int>? manufacturerDataMask,
    Map<BleUuid, List<int>?> serviceData = const {}, // null value = presence only
    List<DeviceId> deviceIds = const [], // portable "only these devices" [D-6]
    String? address,                 // Android public address only; BleNotSupported elsewhere [D-6]
  });
}

final class ScanOptions {
  const ScanOptions({
    ScanMode mode = ScanMode.balanced,         // hint H-1
    bool allowDuplicates = false,
    Duration? duplicateWindow,
    bool legacyOnly = false,                   // true where unsupported → BleNotSupported
    ScanPhy phy = ScanPhy.all,                 // non-all where unsupported → BleNotSupported
    ScanThrottleGuard throttleGuard = const ScanThrottleGuard(), // Android [D-7]
  });
}
enum ScanMode { lowPower, balanced, lowLatency, opportunistic }
enum ScanPhy { all, le1M, leCoded }
final class ScanThrottleGuard {
  const ScanThrottleGuard({
    int maxStarts = 5,
    Duration window = const Duration(seconds: 30),
    ThrottleAction onExceeded = ThrottleAction.wait,
  });
}
enum ThrottleAction { wait, fail }

final class ScanResult {
  DeviceId get deviceId;
  String? get name;              // advertised local name, else OS-cached name
  int get rssi;
  Advertisement get advertisement;
  DateTime get timestamp;
}

final class Advertisement {
  String? get localName;
  List<BleUuid> get serviceUuids;
  List<BleUuid> get solicitedServiceUuids;
  Map<int, Uint8List> get manufacturerData;
  Map<BleUuid, Uint8List> get serviceData;
  int? get txPowerLevel;
  bool? get connectable;
  Uint8List? get rawBytes;            // null where capabilities.rawAdvertisementBytes is false
  AdvertisementPhy get primaryPhy;    // unknown where not reported
  AdvertisementPhy get secondaryPhy;
}
enum AdvertisementPhy { unknown, none, le1M, le2M, leCoded }

final class BleDevice {
  DeviceId get id;
  String? get name;
}
final class SystemConnectionEvent {
  DeviceId get id;
  bool get connected;
}

final class ConnectOptions {
  const ConnectOptions({
    Duration timeout = const Duration(seconds: 15),
    ReconnectPolicy reconnect = const ReconnectPolicy.none(),
    bool requestMtu = true,           // hint H-3; Android requests 517 [D-4]
    bool discover = true,
    Duration operationTimeout = const Duration(seconds: 10), // default per GATT op [D-20]
  });
}

/// What a session does after an unexpected disconnect. [D-10]
sealed class ReconnectPolicy {
  const factory ReconnectPolicy.none() = NoReconnect;
  /// Dart-driven direct connects with exponential backoff and ±20 % jitter.
  const factory ReconnectPolicy.backoff({
    int? maxAttempts,                                   // null = until disconnect()
    Duration initialDelay,                              // default 1 s
    Duration maxDelay,                                  // default 30 s
    double factor,                                      // default 2.0
  }) = BackoffReconnect;
  /// OS-driven: Android autoConnect=true, iOS pending connect (+ iOS 17 auto-reconnect option).
  /// Waits without a timeout until the device returns or disconnect() is called.
  const factory ReconnectPolicy.system() = SystemReconnect;
}
final class NoReconnect implements ReconnectPolicy {
  const NoReconnect();
}
final class BackoffReconnect implements ReconnectPolicy {
  const BackoffReconnect({
    int? maxAttempts,
    Duration initialDelay = const Duration(seconds: 1),
    Duration maxDelay = const Duration(seconds: 30),
    double factor = 2.0,
  });
}
final class SystemReconnect implements ReconnectPolicy {
  const SystemReconnect();
}
```

---

## 4. `BleSession`

```dart
final class BleSession {
  DeviceId get deviceId;
  Stream<SessionState> get states;   // completes after `closed`
  SessionState get state;

  /// Idempotent. Ends reconnects. Running and queued operations fail with BleDisconnected.
  Future<void> disconnect();

  // ---- discovery ----
  /// Always rediscovers. Returns every attribute the OS exposes to apps (iOS hides GAP/GATT/HID;
  /// Web only exposes services declared when the device was picked).
  Future<GattDatabase> discover();
  GattDatabase? get gatt;
  /// Error event BleNotSupported, then close, where capabilities.servicesChangedEvent is false. [D-9]
  Stream<void> get servicesChanged;

  // ---- GATT client (queued) ----
  Future<Uint8List> read(GattCharacteristic c, {Duration? timeout});
  Future<void> write(
    GattCharacteristic c,
    List<int> value, {
    WriteType type = WriteType.withResponse,
    Duration? timeout,
  });
  /// Chunks to maxWriteLength(type) with flow control. Default withResponse [D-21].
  /// Throws BleWriteIncomplete(bytesSent, cause) on failure or cancellation.
  Future<void> writeLarge(
    GattCharacteristic c,
    List<int> value, {
    WriteType type = WriteType.withResponse,
    int? chunkSize,
    void Function(int sent, int total)? onProgress,
    BleCancellation? cancellation,
  });
  /// Completes when the CCCD write succeeded; values received after that go to `values`.
  Future<BleSubscription> subscribe(GattCharacteristic c, {SubscribeMode mode = SubscribeMode.auto});
  Future<Uint8List> readDescriptor(GattDescriptor d, {Duration? timeout});
  /// The CCCD (0x2902) → BleInvalidArgument; use subscribe().
  Future<void> writeDescriptor(GattDescriptor d, List<int> value, {Duration? timeout});
  /// Android only (else BleNotSupported before body runs). Holds the queue; inside body only `tx`
  /// may be used — other calls on this session throw BleInvalidState.
  Future<T> reliableWrite<T>(Future<T> Function(ReliableWriteTransaction tx) body);

  // ---- link ----
  int get mtu;                         // starts at 23; iOS: maximumWriteValueLength(withoutResponse) + 3
  Stream<int> get mtuChanges;
  Future<int> requestMtu([int desired = 517]); // returns the negotiated MTU (hint H-2) [D-4]
  int maxWriteLength(WriteType type);
  Future<int> readRssi({Duration? timeout});
  Future<void> requestConnectionPriority(ConnectionPriority priority); // H-4 on Android; iOS BleNotSupported
  Future<void> setPreferredPhy({
    required Set<BlePhy> tx,
    required Set<BlePhy> rx,
    CodedPhyOption coded = CodedPhyOption.noPreference,
  });
  Future<PhyInfo> readPhy();

  // ---- security ----
  BondState get bondState;             // unknown where the platform cannot tell (iOS, Web)
  Stream<BondState> get bondStates;
  /// Android; else BleNotSupported [D-11].
  Future<BondState> bond({Duration timeout = const Duration(seconds: 60)});
  /// Android 36+ with a CDM association; else BleNotSupported.
  Future<void> removeBond();

  // ---- L2CAP ----
  Future<L2capChannel> openL2cap(int psm, {bool secure = true});
}

enum SessionState { connecting, connected, reconnecting, disconnecting, closed }
enum WriteType { withResponse, withoutResponse }
enum SubscribeMode { auto, notify, indicate }
enum ConnectionPriority { balanced, high, lowPower }
enum BlePhy { unknown, le1M, le2M, leCoded } // unknown: output only (e.g. newer PHYs); as input → BleInvalidArgument
enum CodedPhyOption { noPreference, s2, s8 }
enum BondState { unknown, none, bonding, bonded }

final class PhyInfo {
  BlePhy get tx;
  BlePhy get rx;
}
final class ReliableWriteTransaction {
  Future<void> write(GattCharacteristic c, List<int> value);
}

final class BleSubscription {
  GattCharacteristic get characteristic;
  SubscribeMode get mode;            // the mode actually in effect (notify or indicate)
  Stream<Uint8List> get values;      // closes with BleDisconnected unless a reconnect policy restores it
  Future<void> cancel();             // disables the CCCD when no other subscription remains
}

/// Cooperative cancellation for long operations.
final class BleCancellation {
  BleCancellation();                 // public constructor
  void cancel();
  bool get isCancelled;
}
```

### 4.1 GATT model

Handles are **logical**: (service UUID + index, characteristic UUID + index, descriptor UUID). The
session re-resolves them after every discovery, including the automatic rediscovery after a
reconnect. A handle throws `BleGattNotFound` only when its attribute no longer exists or the session
is `closed`.

```dart
final class GattDatabase {
  List<GattService> get services;
  GattService? service(BleUuid uuid, {int index = 0});
  /// First characteristic [id] in the first service [service]; throws BleGattNotFound.
  GattCharacteristic characteristic({required BleUuid service, required BleUuid id});
}
final class GattService {
  BleUuid get uuid;
  int get index;                      // nth service with this UUID
  bool get isPrimary;
  List<GattCharacteristic> get characteristics;
  List<GattService> get includedServices;
}
final class GattCharacteristic {
  BleUuid get uuid;
  int get index;                      // nth characteristic with this UUID in its service
  GattService get service;
  CharacteristicProperties get properties;
  List<GattDescriptor> get descriptors;
}
final class GattDescriptor {
  BleUuid get uuid;
  GattCharacteristic get characteristic;
}

final class CharacteristicProperties {
  const CharacteristicProperties({
    bool read = false,
    bool write = false,
    bool writeWithoutResponse = false,
    bool notify = false,
    bool indicate = false,
  });
  bool get read;
  bool get write;
  bool get writeWithoutResponse;
  bool get notify;
  bool get indicate;
  bool get authenticatedSignedWrites; // client side only (from discovery)
  bool get broadcast;                 // client side only
  bool get extendedProperties;        // client side only
}
```

---

## 5. L2CAP

```dart
final class L2capChannel {
  int get psm;
  DeviceId get peer;
  Stream<Uint8List> get input;        // single-subscription
  Future<void> write(List<int> data); // completes when the OS stream accepted all bytes
  Future<void> close();
}
final class L2capServer {
  int get psm;                        // chosen by the OS on every platform
  Stream<L2capChannel> get channels;  // single-subscription
  Future<void> close();
}
```
Publishing the PSM to clients (e.g. in a GATT characteristic) is the app's job; a cookbook recipe
shows how. [D-22]

---

## 6. `BlePeripheral`

```dart
final class BlePeripheral {
  static BlePeripheral get instance;

  Stream<PeripheralServerState> get serverStates; // active / reset (adapter off, OS reset)

  Future<void> addService(GattServiceDefinition service);
  Future<void> removeService(BleUuid uuid);
  Future<void> clearServices();

  Future<AdvertisingSet> advertise(
    AdvertiseData data, {
    AdvertiseData? scanResponse,
    AdvertiseOptions options = const AdvertiseOptions(),
  });

  /// Single-subscription. With no listener, requests are answered requestNotSupported.
  Stream<GattReadRequest> get readRequests;
  /// Single-subscription. Long/prepared writes arrive whole. An iOS multi-attribute batch arrives as
  /// one GattWriteRequest per attribute sharing a `batch` id; the batch answer is the first failure,
  /// else success.
  Stream<GattWriteRequest> get writeRequests;
  Stream<SubscriptionChange> get subscriptions;
  List<BleCentralPeer> subscribers(GattCharacteristicDefinition c);
  /// Android; else an error event BleNotSupported, then close. [D-14]
  Stream<CentralConnectionEvent> get centralConnections;

  /// Completes when the OS accepted the value for every target ("queued"). confirm:true waits for
  /// indication confirmation (Android; else BleNotSupported). A value longer than a target's
  /// maxUpdateLength → BleInvalidArgument. [D-12]
  Future<void> notify(
    GattCharacteristicDefinition c,
    List<int> value, {
    List<BleCentralPeer>? to,
    bool confirm = false,
  });

  Future<L2capServer> publishL2cap({bool secure = true});
}

enum PeripheralServerState { unknown, active, reset }

final class GattServiceDefinition {
  GattServiceDefinition({
    required BleUuid uuid,
    bool primary = true,
    List<GattCharacteristicDefinition> characteristics = const [],
    List<GattServiceDefinition> included = const [],
  });
}
final class GattCharacteristicDefinition {
  GattCharacteristicDefinition({
    required BleUuid uuid,
    required CharacteristicProperties properties,
    required GattPermissions permissions,
    List<int>? staticValue,           // read-only; answered without read requests (iOS: by the OS, Android: by the core)
    List<GattDescriptorDefinition> descriptors = const [],
  });
}
final class GattDescriptorDefinition {
  GattDescriptorDefinition({
    required BleUuid uuid,
    required GattPermissions permissions,
    List<int>? value,
  });
}
final class GattPermissions {
  const GattPermissions({
    bool read = false,
    bool write = false,
    bool encryptedRead = false,
    bool encryptedWrite = false,
  });
}

final class GattReadRequest {
  BleCentralPeer get central;
  GattCharacteristicDefinition get characteristic;
  /// Respond with the full value; the core serves read offsets (long reads) from it.
  void respond(List<int> value);
  void fail(GattStatus status);
}
final class GattWriteRequest {
  BleCentralPeer get central;
  GattCharacteristicDefinition get characteristic;
  Uint8List get value;
  bool get responseNeeded;
  int? get batch;
  void respond();
  void fail(GattStatus status);
}
final class SubscriptionChange {
  BleCentralPeer get central;
  GattCharacteristicDefinition get characteristic;
  bool get subscribed;
}
final class BleCentralPeer {
  DeviceId get id;
  int get maxUpdateLength;
}
final class CentralConnectionEvent {
  BleCentralPeer get central;
  bool get connected;
}

/// Growable value set (not an enum). [D-17]
final class GattStatus {
  const GattStatus.application(int code); // ATT application errors 0x80–0x9F
  int get code;
  // One `static const GattStatus` per ATT error code: success, readNotPermitted,
  // writeNotPermitted, insufficientAuthentication, requestNotSupported, invalidOffset,
  // insufficientAuthorization, prepareQueueFull, attributeNotFound, attributeNotLong,
  // invalidAttributeLength, unlikelyError, insufficientEncryption, insufficientResources.
}

final class AdvertiseData {
  const AdvertiseData({
    String? localName,
    List<BleUuid> serviceUuids = const [],
    Map<int, List<int>> manufacturerData = const {},
    Map<BleUuid, List<int>> serviceData = const {},
    bool includeTxPower = false,
  });
}
/// null = OS default (never throws). A non-null value the platform cannot honour → BleNotSupported.
final class AdvertiseOptions {
  const AdvertiseOptions({
    bool? connectable,
    bool? discoverable,
    AdvertiseInterval? interval,
    AdvertiseTxPower? txPower,
    bool extended = false,
    BlePhy? primaryPhy,
    BlePhy? secondaryPhy,
    PeriodicAdvertising? periodic,
    Duration? timeout,
  });
}
enum AdvertiseInterval { low, balanced, high }   // high = most frequent
enum AdvertiseTxPower { ultraLow, low, medium, high }
final class PeriodicAdvertising {
  const PeriodicAdvertising({
    required AdvertiseData data,
    AdvertiseInterval interval = AdvertiseInterval.balanced,
    bool includeTxPower = false,
  });
}
final class AdvertisingSet {
  Future<AdvertiseStopReason> get stopped; // completes when advertising ends
  Future<void> stop();                     // idempotent
  Future<void> update(AdvertiseData data, {AdvertiseData? scanResponse});
}
enum AdvertiseStopReason { unknown, stopped, timeout, adapterOff, osReset }
```

---

## 7. `BleAccessories` — system device picker / pairing UI

```dart
final class BleAccessories {
  static BleAccessories get instance;
  /// Android 26+: CompanionDeviceManager. iOS 18+: AccessorySetupKit. Web: requestDevice
  /// (the only way to find devices there; must be called from a user gesture).
  /// Returns null if the user cancels.
  Future<PairedAccessory?> pick(AccessoryRequest request);
  Future<List<PairedAccessory>> list();
  Future<void> remove(PairedAccessory accessory);
}
final class AccessoryRequest {
  const AccessoryRequest({
    List<BleUuid> services = const [],
    List<BleUuid> optionalServices = const [], // Web: services the app may use after picking
    String? namePrefix,
    int? manufacturerId,
    List<int>? manufacturerData,
    String? displayName,                       // iOS picker text
    bool singleDevice = true,
  });
}
final class PairedAccessory {
  DeviceId get deviceId;
  String? get displayName;
  String get platformId;
}
```
AccessorySetupKit mode on iOS changes permissions and scanning (ios.md §5). **[D-19]**

---

## 8. `BleBackground` (Phase 5)

```dart
final class BleBackground {
  static BleBackground get instance;

  /// Android 26+ PendingIntent scan; iOS needs bluetooth-central and a service UUID in every filter.
  /// The callback runs in a background isolate, also on cold start. [D-13]
  Future<void> startScan({required List<ScanFilter> filters, required BackgroundScanCallback callback});
  Future<void> stopScan();

  /// iOS state restoration. Stores the opt-in natively; from the next launch on, managers are
  /// created at plugin registration with restore ids "$id.central" / "$id.peripheral". [D-16]
  Future<void> enableRestoration({String id = 'one_ble_connect'});
  Future<void> disableRestoration();
  /// Restored sessions/subscriptions, replayed once to the first listener on the main isolate.
  Stream<RestoredState> get restored;

  /// Android: optional connectedDevice foreground service that keeps sessions alive. [D-11]
  Future<void> startForegroundService(ForegroundServiceConfig config);
  Future<void> stopForegroundService();
}
/// Must be a top-level or static function.
typedef BackgroundScanCallback = Future<void> Function(List<ScanResult> results);
final class RestoredState {
  List<BleSession> get sessions;
  List<BleSubscription> get subscriptions;
  bool get wasScanning;
}
final class ForegroundServiceConfig {
  const ForegroundServiceConfig({
    required String notificationTitle,
    String? notificationText,
    String? notificationIcon,
    String channelName = 'Bluetooth',
  });
}
```

---

## 9. Logging

```dart
enum BleLogLevel { trace, debug, info, warning, error, off }
final class BleLogRecord {
  DateTime get time;
  BleLogLevel get level;
  String get category;               // "scan", "gatt", "queue", "native.android", ...
  String get message;
  DeviceId? get deviceId;
  Object? get error;
}
```
No telemetry. Nothing leaves the device.

---

## 10. Helpers and testing libraries — **proposed addendum (ADR-0008), awaiting approval**

Not covered by the G1 approval. Nothing here is implemented until the maintainer approves ADR-0008.

### 10.1 `package:one_ble_connect/helpers.dart` (pure Dart; tree-shaken when unused)

```dart
// ---- UUID names (T-217) ----
extension BleUuidNames on BleUuid {
  String? get sigName;               // "Heart Rate", "Battery Level", ...; null if unknown
}
abstract final class BleUuids {      // constants for the services/characteristics used by the codecs
  static final BleUuid heartRateService, heartRateMeasurement, batteryService, batteryLevel,
      deviceInformationService, manufacturerName, modelNumber, serialNumber, hardwareRevision,
      firmwareRevision, softwareRevision, systemId, pnpId, environmentalSensingService,
      temperature, humidity, pressure, currentTimeService, currentTime, cyclingSpeedAndCadenceService,
      cscMeasurement, runningSpeedAndCadenceService, rscMeasurement, bloodPressureService,
      bloodPressureMeasurement, glucoseService, glucoseMeasurement, weightScaleService,
      weightMeasurement, clientCharacteristicConfiguration, characteristicUserDescription;
}

// ---- Bytes (T-217) ----
final class ByteReader {
  ByteReader(List<int> bytes, {Endian endian = Endian.little});
  int get remaining;
  int uint8(); int int8(); int uint16(); int int16(); int uint24(); int int24();
  int uint32(); int int32(); int uint48(); int uint64();
  double sfloat();                   // IEEE 11073-20601 16-bit (NaN, NRes, ±INFINITY handled)
  double float();                    // IEEE 11073-20601 32-bit
  double float32(); double float64();
  Uint8List bytes(int length);
  String utf8([int? length]);        // rest of the buffer when length is null
  // Reading past the end throws RangeError.
}
final class ByteWriter {
  ByteWriter({Endian endian = Endian.little});
  void uint8(int v); void int8(int v); void uint16(int v); void int16(int v); void uint24(int v);
  void int24(int v); void uint32(int v); void int32(int v); void uint48(int v); void uint64(int v);
  void sfloat(double v); void float(double v); void float32(double v); void float64(double v);
  void bytes(List<int> v); void utf8(String v);
  Uint8List toBytes();
  // Out-of-range values throw RangeError.
}

// ---- Advertising data (T-218) ----
final class AdStructure { int get type; Uint8List get data; }
abstract final class AdvertisementParser {
  /// Splits raw advertising + scan-response bytes into AD structures (Core Spec Supplement Part A).
  static List<AdStructure> structures(List<int> raw);   // FormatException on malformed length
  /// Same fields as the plugin's Advertisement, built from raw bytes.
  static Advertisement parse(List<int> raw);
}

// ---- Beacons (T-218) ----
final class IBeacon { BleUuid get proximityUuid; int get major; int get minor; int get measuredPower;
  static IBeacon? tryParse(Advertisement a); }          // from manufacturer data 0x004C type 0x02
sealed class EddystoneFrame { static EddystoneFrame? tryParse(Advertisement a); }  // service data 0xFEAA
final class EddystoneUid extends EddystoneFrame { int get txPower; Uint8List get namespace; Uint8List get instance; }
final class EddystoneUrl extends EddystoneFrame { int get txPower; Uri get url; }
final class EddystoneTlm extends EddystoneFrame { int get batteryMillivolts; double? get temperature;
  int get advertisingCount; Duration get uptime; }
final class EddystoneEid extends EddystoneFrame { int get txPower; Uint8List get eid; }
final class AltBeacon { int get manufacturerId; Uint8List get beaconId; int get referenceRssi;
  int get reserved; static AltBeacon? tryParse(Advertisement a); }

// ---- Profile codecs (T-219) ----
// Each value type has `static T decode(List<int> bytes)` (FormatException on malformed input) and,
// where a client may write or a peripheral may send it, `Uint8List encode()`.
final class BatteryLevel { int get percent; }
final class PnpId { int get vendorIdSource; int get vendorId; int get productId; int get productVersion; }
final class SystemId { int get manufacturerId; int get organizationallyUniqueId; }
// Device Information strings are plain UTF-8: ByteReader.utf8().
final class HeartRateMeasurement { int get bpm; bool? get sensorContact; int? get energyExpendedKj;
  List<Duration> get rrIntervals; }
final class Temperature { double get celsius; }          // Environmental Sensing 0x2A6E
final class Humidity { double get percent; }             // 0x2A6F
final class Pressure { double get pascal; }              // 0x2A6D
final class CurrentTime { DateTime get time; int get dayOfWeek; int get fractions256; int get adjustReason; }
final class CscMeasurement { int? get cumulativeWheelRevolutions; Duration? get lastWheelEventTime;
  int? get cumulativeCrankRevolutions; Duration? get lastCrankEventTime; }
final class RscMeasurement { double get speedMetersPerSecond; int get cadence; double? get strideLengthMeters;
  double? get totalDistanceMeters; bool get running; }
final class BloodPressureMeasurement { double get systolic; double get diastolic; double get meanArterial;
  BloodPressureUnit get unit; DateTime? get timestamp; double? get pulseRate; int? get userId; int? get status; }
enum BloodPressureUnit { mmHg, kPa }
final class GlucoseMeasurement { int get sequenceNumber; DateTime get baseTime; Duration? get timeOffset;
  double? get concentration; GlucoseUnit? get unit; int? get type; int? get sampleLocation; int? get sensorStatus; }
enum GlucoseUnit { kgPerLiter, molPerLiter }
final class WeightMeasurement { double get weight; WeightUnit get unit; DateTime? get timestamp; int? get userId;
  double? get bmi; double? get height; }
enum WeightUnit { kilogram, pound }
```

### 10.2 `package:one_ble_connect_testing`

```dart
/// In-memory backend. install() registers it as the platform; every BLE call of the app under test
/// goes to it. Time comes from the injectable clock, so fake_async controls all delays.
final class FakeBle {
  static FakeBle install({FakeProfile profile = FakeProfile.android34});
  static void uninstall();

  FakeProfile get profile; set profile(FakeProfile value);   // capabilities + OS behaviour
  AdapterState get adapterState; set adapterState(AdapterState value);
  void setPermission(String nativeName, BlePermissionState state);
  bool locationServicesOn;

  void addPeripheral(VirtualPeripheral peripheral);           // advertises while added
  void removePeripheral(DeviceId id);
  List<VirtualPeripheral> get peripherals;

  /// Next native call named [operation] ("connect", "read", "startScan", …) fails like the OS would.
  void failNext(String operation, {required int nativeCode, String nativeDomain = 'gatt'});
  /// Delays every native completion of [operation] (default zero).
  void setLatency(String operation, Duration latency);

  List<FakeCall> get calls;                                    // recorded native calls, for assertions
  void addCentral(VirtualCentral central);                     // peripheral-role tests (T-215b)
}
final class FakeCall { String get operation; List<Object?> get arguments; DateTime get at; }

/// A capability + behaviour profile: Android API level or iOS version.
final class FakeProfile {
  static const FakeProfile android24, android30, android31, android33, android34, android36, ios13, ios17, ios18;
  FakeProfile copyWith({Map<String, Object?> capabilities});  // override single capabilities
  bool get isAndroid; int? get androidApi; String? get iosVersion;
}

/// A scripted remote device for the central role.
final class VirtualPeripheral {
  VirtualPeripheral({required DeviceId id, String? name, int rssi = -60,
      VirtualAdvertisement advertisement = const VirtualAdvertisement(),
      List<VirtualService> services = const [], bool connectable = true});
  /// The conformance peer OBC-CONF (docs/spec/conformance.md "Peer"), attribute for attribute.
  factory VirtualPeripheral.conformancePeer({DeviceId id});
  DeviceId get id;
  bool get connected;
  void notify(BleUuid characteristic, List<int> value, {int index = 0});
  void disconnect({int reason = 0x13});
  void setServices(List<VirtualService> services);             // raises services changed when connected
  void setAdvertisement(VirtualAdvertisement advertisement);
  void setRssi(int rssi);
  bool requiresBonding;                                        // encrypted attributes fail until bonded
}
final class VirtualAdvertisement {
  const VirtualAdvertisement({String? localName, List<BleUuid> serviceUuids = const [],
      Map<int, List<int>> manufacturerData = const {}, Map<BleUuid, List<int>> serviceData = const {},
      int? txPowerLevel, bool extended = false});
}
final class VirtualService {
  VirtualService({required BleUuid uuid, bool primary = true, List<VirtualCharacteristic> characteristics = const [],
      List<VirtualService> included = const []});
}
final class VirtualCharacteristic {
  VirtualCharacteristic({required BleUuid uuid, required CharacteristicProperties properties,
      List<int> value = const [], List<VirtualDescriptor> descriptors = const [], bool encrypted = false,
      FutureOr<List<int>> Function()? onRead, FutureOr<void> Function(Uint8List value)? onWrite});
  Uint8List value;
}
final class VirtualDescriptor { VirtualDescriptor({required BleUuid uuid, List<int> value = const [], bool writable = false}); }

/// A scripted remote central for the peripheral role (T-215b).
final class VirtualCentral {
  VirtualCentral({required DeviceId id, int maxUpdateLength = 20});
  Future<void> connect(); Future<void> disconnect();
  Future<Uint8List> read(BleUuid service, BleUuid characteristic, {int offset = 0});
  Future<void> write(BleUuid service, BleUuid characteristic, List<int> value, {bool withResponse = true});
  Future<void> writeBatch(List<(BleUuid service, BleUuid characteristic, List<int> value)> writes); // iOS-style batch
  Future<Stream<Uint8List>> subscribe(BleUuid service, BleUuid characteristic, {bool indicate = false});
  List<int>? lastAttError;
}
```

---

## 11. Errors

```dart
sealed class BleException implements Exception {
  String get message;
  int? get nativeCode;        // raw platform status, when there is one
  Object? get nativeDetails;  // platform name/description, for logs
}
final class BleNotSupported extends BleException { String get feature; }
final class BlePermissionDenied extends BleException { List<String> get permissions; bool get permanent; }
final class BlePoweredOff extends BleException {}
final class BleMisconfigured extends BleException { String get fix; }
final class BleTimeout extends BleException { BleTimeoutOperation get operation; Duration get after; }
final class BleConnectionFailed extends BleException { DeviceId get id; }
final class BleDisconnected extends BleException { DeviceId get id; }
final class BleCancelled extends BleException {}            // cancelConnect / BleCancellation
final class BleGattError extends BleException { GattStatus get status; bool get isSecurity; }
final class BleGattNotFound extends BleException { String get what; }
final class BleWriteIncomplete extends BleException { int get bytesSent; BleException get cause; }
final class BleBusy extends BleException {}
final class BleScanInProgress extends BleException {}
final class BleScanThrottled extends BleException { Duration get retryAfter; }
final class BleResourceExhausted extends BleException {}
final class BleAdvertiseDataTooLarge extends BleException { int get maxBytes; }
final class BleInvalidArgument extends BleException {}
final class BleInvalidState extends BleException {}         // API misuse, e.g. a second respond()
final class BleUnknownError extends BleException {}

/// Growable value set. [D-17]
final class BleTimeoutOperation {
  String get name;
  // One `static const BleTimeoutOperation` each: connect, read, write, readDescriptor,
  // writeDescriptor, subscribe, discover, mtu, rssi, phy, bond, l2cap, serverResponse.
}
```

---

## 12. Out of scope for 1.0 (recorded in BACKLOG.md)

Connection-parameter events (Android 37.2+ only), peripheral-side connection latency (iOS only),
clearing the GATT cache (no public API), Bluetooth Classic transport.

---

## 13. Decisions for the maintainer (G1)

| # | Decision | Proposal |
|---|---|---|
| D-1 | Android minimum **app target SDK** | 31. `prepare()` returns `misconfigured`; every other call throws `BleMisconfigured`. |
| D-2 | Location on Android | `BLUETOOTH_SCAN` merged with `neverForLocation`. Apps needing location-derived scans pass `scanForLocation: true` and override the manifest (documented). |
| D-3 | Bluetooth on/off | No `enable()`/`disable()`; only `requestEnable()` (Android dialog). |
| D-4 | MTU | `requestMtu()` returns the negotiated value. Android requests 517 after connect by default. iOS returns the current MTU. |
| D-5 | Hints | Exactly H-1..H-5 (§0.6) may be ignored silently; everything else throws `BleNotSupported`. |
| D-6 | Device filter / identity | `ScanFilter.deviceIds` is portable; `address` is Android-only. `DeviceId` stays opaque (no address type in 1.0). |
| D-7 | Android scan throttle | Guard on: 5 starts / 30 s, action `wait`. |
| D-8 | Dart-side filtering | Native filters where available, the rest in Dart. iOS background: every filter must contain a service UUID (other conditions still applied in Dart); filters without one throw. |
| D-9 | Unavailable streams | Error event `BleNotSupported`, then close. |
| D-10 | Reconnect | Default `none`; `backoff` (Dart) and `system` (OS) available. |
| D-11 | Bonding / Android background | (a) `bond()` Android only; iOS pairing is OS-driven (cookbook recipe). (b) Plugin ships an optional `connectedDevice` foreground service controlled from Dart. |
| D-12 | Server `notify()` | Completes when queued; `confirm: true` waits for indication confirmation (Android). Never truncates. |
| D-13 | Background scan delivery | Headless callback in a background isolate. Restoration is replayed on the main isolate. |
| D-14 | Connection events | `systemConnectionEvents` (iOS 13+; Android CDM only; relies on unconfirmed iOS behaviour, ios.md §10 #17). `centralConnections` Android only. PLAN matrix gets a "Peripheral: connection events" row: Android ✅, iOS ❌. |
| D-15 | Platform matrix | Adopt android.md §9 + ios.md §10a, legend split "⚠️ API n+" / "⚠️ differs". Web "Scan with filters" becomes "via device picker" (`BleAccessories.pick`). |
| D-16 | iOS manager creation | Lazy, unless restoration was enabled (then created at plugin registration on later launches). `checkPermissions`/`states` never create a manager before the app asks. |
| D-17 | API evolution | `BleException` subtypes frozen at 1.0 (new failures → existing subtype + code). `GattStatus`, `BleTimeoutOperation` are growable classes. Enums are closed; `unknown` members added now. |
| D-18 | Concurrent scans | One scan per app; a second `scan()` errors with `BleScanInProgress` (no merging). |
| D-19 | iOS AccessorySetupKit mode | Opt-in per app; when on, `prepare()` skips the Bluetooth prompt and `scan()` only returns accessories picked via `BleAccessories`. Needs device tests before Phase 5. |
| D-20 | Default timeouts | Connect 15 s, GATT op 10 s, bond 60 s, server response 25 s. A GATT op timeout **disconnects the session** (behavior.md B-Q-2). |
| D-21 | `writeLarge` default | `withResponse` (safe); `withoutResponse` is opt-in for throughput. |
| D-22 | L2CAP PSM exchange | App's job + cookbook recipe; no helper in 1.0. |
| D-23 | `connect()` completes after MTU + discovery | Yes by default. An MTU failure is logged, not fatal; a discovery failure fails `connect`. |
| D-24 | iOS read vs notification | Accept the platform behaviour (behavior.md B-GR-2): a pending read may be completed by a notification value. Documented, not hidden. |
