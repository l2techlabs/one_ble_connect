# one_ble_connect — Public API specification

Status: **approved at G1 (2026-12-10)** — changes now need an ADR and maintainer approval · Task: T-103 · Inputs: PLAN.md §2 and Appendix A, `platform/android.md` (T-101),
`platform/ios.md` (T-102). Behaviour (ordering, timeouts, cancellation, disconnect) is in `behavior.md`.

This is the contract for `package:one_ble_connect`. **G1 approves §0–§9 and §11–§13.** The helpers
library and the testing package (§10) are an addendum (ADR-0008, ADR-0009 approved; ADR-0010 pending).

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
   (Android only; elsewhere opens the app page), `systemConnectionEvents(services)` (iOS only;
   Android CDM events are per associated device). `capabilities` reports whether H-1..H-4 are honoured. Everything else is a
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
  /// devices; else an error event BleNotSupported, then close). [D-14] Android: `services` is
  /// ignored (H-5 platform-scoped). One filter at a time; needs services or ids [B-CN-11].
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

**Amendment (maintainer, 2026-12-10, PR #18):** read access is part of the API for these value types:
`GattPermissions` getters `read`, `write`, `encryptedRead`, `encryptedWrite` and value `==`/`hashCode`;
`CharacteristicProperties` value `==`/`hashCode`; `AdvertiseData` getters `localName`, `serviceUuids`,
`manufacturerData`, `serviceData`, `includeTxPower` (they return the caller's collections, since the const
constructor cannot copy). In the testing package (§10.2), `VirtualAdvertisement`, `VirtualService`,
`VirtualCharacteristic` and `VirtualDescriptor` expose read-only getters for their constructor parameters,
and `VirtualAttError` / `FakeCall` have readable `toString`.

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

  /// Android 26+ PendingIntent scan; iOS needs bluetooth-central and a service UUID in every filter
  /// (a filter without one → BleInvalidArgument).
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
  /// iOS/macOS: both calls throw BleNotSupported.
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

## 10. Helpers and testing libraries — **§10.1 and §10.2 approved 2026-12-10 (ADR-0008, ADR-0009)**

§10.1 (ADR-0008) and §10.2 (ADR-0009) were approved by the maintainer on 2026-12-10. §10.3 is a
placeholder for ADR-0010, which needs its own approval before T-215b.

### 10.1 `package:one_ble_connect/helpers.dart` — ADR-0008 (pure Dart, platform-neutral)

A separate library: apps that don't import it pay nothing, and importing it without using it costs
≤ 1 KiB of AOT snapshot (T-217 check). Sources: Bluetooth Core Specification Supplement (CSS) Part A,
GATT Specification Supplement (GSS), Assigned Numbers, IEEE 11073-20601 (via the GSS `medfloat16` /
`medfloat32` types), the Eddystone and AltBeacon specifications, and Apple's published iBeacon layout.

**Error rules.** Decoders and parsers throw only `FormatException`: input too short or too long for
the fields its flags announce, a malformed AD structure. Reserved flag bits are ignored; reserved
*values* of a field that still has a meaning are returned raw. Constructors and encoders validate
and throw `RangeError` (out-of-range number) or `ArgumentError` (other bad input). `try…` functions
never throw; they return `null`.

```dart
// ---- UUID names (T-217) ----
extension BleUuidNames on BleUuid {
  String? get sigName;               // "Heart Rate", "Battery Level", ...; null if unknown (scope: ADR-0008 Q-a)
}
abstract final class BleUuids {      // namespace of constants for the attributes the codecs use
  static final BleUuid heartRateService, heartRateMeasurement, batteryService, batteryLevel,
      deviceInformationService, manufacturerNameString, modelNumberString, serialNumberString,
      hardwareRevisionString, firmwareRevisionString, softwareRevisionString, systemId, pnpId,
      environmentalSensingService, temperature, humidity, pressure, currentTimeService, currentTime,
      cyclingSpeedAndCadenceService, cscMeasurement, runningSpeedAndCadenceService, rscMeasurement,
      bloodPressureService, bloodPressureMeasurement, glucoseService, glucoseMeasurement,
      weightScaleService, weightMeasurement, clientCharacteristicConfiguration,
      characteristicUserDescription;
}

// ---- Bytes (T-217) ----
final class ByteReader {
  ByteReader(List<int> bytes, {Endian endian = Endian.little});   // bytes are copied
  int get offset; int get remaining;
  void skip(int length);
  int uint8(); int int8(); int uint16(); int int16(); int uint24(); int int24();
  int uint32(); int int32(); int uint48();
  MedFloat medfloat16();             // GSS medfloat16 = IEEE 11073-20601 SFLOAT
  MedFloat medfloat32();             // GSS medfloat32 = IEEE 11073-20601 FLOAT
  double float32(); double float64(); // IEEE 754
  Uint8List bytes(int length);
  String utf8([int? length]);        // rest of the buffer when null; malformed UTF-8 → FormatException
  // Reading past the end throws RangeError (codecs turn it into FormatException).
}
final class ByteWriter {
  ByteWriter({Endian endian = Endian.little});
  void uint8(int v); void int8(int v); void uint16(int v); void int16(int v); void uint24(int v);
  void int24(int v); void uint32(int v); void int32(int v); void uint48(int v);
  /// Finite [value] → mantissa × 10^exponent. With [exponent] given: mantissa = value / 10^exponent
  /// rounded half away from zero, written as is. Without: round at the smallest exponent whose
  /// mantissa fits (most precision), then write the canonical form — the fewest digits that represent
  /// that rounded value exactly (trailing decimal zeros moved into the exponent; 0.1 → (1, −1),
  /// 100 → (1, 2), 0 → (0, 0)). Finite mantissa range ±2045 (16-bit) / ±8388605 (32-bit), so a finite value never
  /// collides with a special bit pattern; exponent −8..7 / −128..127. Out of range → RangeError.
  /// NaN → NaN, ±infinity → ±INFINITY.
  void medfloat16(double value, {int? exponent});
  void medfloat32(double value, {int? exponent});
  void medfloat16Exact(MedFloat value); void medfloat32Exact(MedFloat value); // as is, incl. NRes / reserved
  void float32(double v); void float64(double v);
  void bytes(List<int> v); void utf8(String v);
  Uint8List toBytes();
  // Out-of-range values throw RangeError.
}

/// A GSS medfloat16 / medfloat32 value: exact decimal (mantissa, exponent) or a special value.
/// Specials (exponent 0): NaN 0x07FF / 0x007FFFFF, NRes 0x0800 / 0x00800000,
/// +INFINITY 0x07FE / 0x007FFFFE, −INFINITY 0x0802 / 0x00800002, reserved 0x0801 / 0x00800001.
final class MedFloat {
  const MedFloat(int mantissa, int exponent);     // finite; range checked when written
  const MedFloat.nan(); const MedFloat.nRes(); const MedFloat.reserved();
  const MedFloat.positiveInfinity(); const MedFloat.negativeInfinity();
  int? get mantissa; int? get exponent;           // null for special values
  double get value;    // mantissa × 10^exponent; NaN for NaN, NRes and reserved; ±double.infinity
  bool get isFinite; bool get isNaN; bool get isNRes; bool get isReserved;
  bool get isPositiveInfinity; bool get isNegativeInfinity;
  // == and hashCode compare (mantissa, exponent) or the special kind, not `value`.
}

// ---- Advertising data (T-218) ----
/// Parses AD structures (CSS Part A) of the advertising data and, if given, the scan response into
/// the plugin's Advertisement. Each part ends at its last byte or at a zero-length AD structure
/// (the rest is non-significant padding, not an error). A length running past the end, or a field
/// whose length its AD type does not allow (e.g. an odd-length 16-bit UUID list, manufacturer data
/// shorter than 2 bytes), throws FormatException.
/// Fields: localName = Complete Local Name if present, else Shortened Local Name (UTF-8, malformed
/// bytes replaced with U+FFFD); serviceUuids = complete + incomplete 16/32/128-bit lists, in order,
/// duplicates removed; solicitedServiceUuids likewise (0x14, 0x1F, 0x15); serviceData from 0x16,
/// 0x20, 0x21; manufacturerData from 0xFF (company id little-endian) — a repeated company id or
/// service-data UUID: the **last** one wins (scan response after advertising data); txPowerLevel
/// from 0x0A (int8). Flags and other AD types are not represented. connectable = null,
/// primaryPhy = secondaryPhy = unknown, rawBytes = advertisingData followed by scanResponse, as given.
Advertisement parseAdvertisement(List<int> advertisingData, {List<int>? scanResponse});

/// Builds one AD payload (advertising data or scan response) in this fixed order: Flags (when
/// non-null), complete 16/32/128-bit service UUID lists, solicited lists, service data (by UUID
/// size), manufacturer data (ascending company id), tx power, local name (shortened type 0x08 when
/// [shortenedName]). No length limit is applied; callers check the 31 / 251 / 1650-byte limits.
/// Used by app tests and by one_ble_connect_testing for VirtualPeripheral raw bytes.
Uint8List encodeAdvertisingData({
  int? flags = 0x06,               // LE General Discoverable, BR/EDR not supported
  String? localName,
  bool shortenedName = false,
  List<BleUuid> serviceUuids = const [],
  List<BleUuid> solicitedServiceUuids = const [],
  Map<BleUuid, List<int>> serviceData = const {},
  Map<int, List<int>> manufacturerData = const {},
  int? txPowerLevel,
});

// ---- Beacons (T-218). Read from an Advertisement; never throw; null when the frame doesn't match. ----
/// Apple's published layout: manufacturer data company 0x004C, payload 02 15 + proximity UUID (16
/// bytes, big-endian = canonical string order; NOT BleUuid.fromBytes, which is little-endian) +
/// major (uint16 BE) + minor (uint16 BE) + measured power (int8, dBm at 1 m). Name: ADR-0008 Q-b.
/// Apple's proximity-beacon ("iBeacon") frame, publicly documented layout. Named neutrally (ADR-0008 Q-b).
final class AppleProximityBeacon {
  BleUuid get proximityUuid; int get major; int get minor; int get measuredPower;
  static AppleProximityBeacon? tryParse(Advertisement advertisement);
}
/// Service data for 16-bit UUID 0xFEAA. All multi-byte fields big-endian. Frame types: 0x00 UID,
/// 0x10 URL, 0x20 TLM; EID (0x30) and unknown types → null.
sealed class EddystoneFrame {
  static EddystoneFrame? tryParse(Advertisement advertisement);
}
final class EddystoneUid extends EddystoneFrame {
  int get txPowerAt0m;               // int8 ranging data, dBm
  Uint8List get namespace;           // 10 bytes
  Uint8List get instance;            // 6 bytes; the 2 RFU bytes may be absent (18- or 20-byte frame)
}
/// Scheme prefix byte: 0x00 "http://www.", 0x01 "https://www.", 0x02 "http://", 0x03 "https://".
/// Expansion codes: 0x00 ".com/", 0x01 ".org/", 0x02 ".edu/", 0x03 ".net/", 0x04 ".info/",
/// 0x05 ".biz/", 0x06 ".gov/", 0x07 ".com", 0x08 ".org", 0x09 ".edu", 0x0A ".net", 0x0B ".info",
/// 0x0C ".biz", 0x0D ".gov". Other bytes 0x0E–0x20 and 0x7F–0xFF, an unknown prefix, or a result
/// Uri.tryParse rejects → null.
final class EddystoneUrl extends EddystoneFrame { int get txPowerAt0m; Uri get url; }
/// Only TLM version 0x00 (unencrypted) is parsed; encrypted TLM (0x01) and others → null.
final class EddystoneTlm extends EddystoneFrame {
  int? get batteryMillivolts;        // uint16; 0 = not supported → null
  double? get temperatureCelsius;    // signed 8.8 fixed point; 0x8000 = not supported → null
  int get advertisingCount;          // uint32, PDUs since power-on or reboot
  Duration get uptime;               // uint32 in 0.1 s units since power-on or reboot
}
/// Manufacturer data (any company id) whose payload is BE AC + beacon id (20 bytes) + reference
/// RSSI (int8) + manufacturer reserved (1 byte). First matching entry in manufacturerData order.
final class AltBeacon {
  int get manufacturerId; Uint8List get beaconId; int get referenceRssi; int get reserved;
  static AltBeacon? tryParse(Advertisement advertisement);
}

// ---- Profile codecs (T-219) ----
// Every codec: a public constructor (validates, RangeError), `factory X.decode(List<int> bytes)`
// (FormatException), `Uint8List encode()`. Every codec type, BleDateTime and MedFloat have value
// equality (== and hashCode over all fields; lists compared element-wise), which the round-trip
// guarantee decode(encode(x)) == x relies on.
// Names carry the `Ble` prefix so they don't clash with app types (Temperature, Pressure, …).
// Device Information strings (0x2A24–0x2A29) are plain UTF-8: use dart:convert utf8.decode/encode.

/// GSS Date Time (7 bytes). Wall-clock fields, no time zone. 0 in year/month/day = unknown → null.
final class BleDateTime {
  BleDateTime({int? year, int? month, int? day, int hours = 0, int minutes = 0, int seconds = 0});
  factory BleDateTime.fromDateTime(DateTime time);   // uses time's own wall-clock fields, no conversion
  int? get year; int? get month; int? get day; int get hours; int get minutes; int get seconds;
  DateTime? toLocalDateTime();                       // null if year, month or day is unknown
  // == and hashCode over all six fields (value equality).
}

final class BleBatteryLevel { BleBatteryLevel(int percent); int get percent; }       // 0x2A19 uint8: 0–100 %, 101–255 reserved (accepted, kept raw)
final class BlePnpId { BlePnpId({required int vendorIdSource, required int vendorId,  // 0x2A50
    required int productId, required int productVersion});
  int get vendorIdSource /* 1 = Bluetooth SIG, 2 = USB-IF */; int get vendorId; int get productId; int get productVersion; }
final class BleSystemId { BleSystemId({required int manufacturerIdentifier, required int organizationallyUniqueIdentifier});
  int get manufacturerIdentifier /* 40 bits */; int get organizationallyUniqueIdentifier /* 24 bits */; } // 0x2A23

final class BleHeartRateMeasurement {                 // 0x2A37
  BleHeartRateMeasurement({required int bpm, bool? sensorContact, int? energyExpendedKj,
      List<int> rrIntervals = const []});
  int get bpm;
  bool? get sensorContact;           // null = sensor contact not supported
  int? get energyExpendedKj;
  List<int> get rrIntervals;         // raw, 1/1024 s units (exact; round-trips)
  List<Duration> get rrIntervalDurations;            // rounded to microseconds
  /// bpm ≤ 255 → uint8 format unless [forceUint16]; bpm > 255 → uint16.
  Uint8List encode({bool forceUint16 = false});
}

final class BleTemperature { BleTemperature(double? celsius); double? get celsius; }  // 0x2A6E sint16 0.01 °C; 0x8000 = unknown → null
final class BleHumidity { BleHumidity(double? percent); double? get percent; }       // 0x2A6F uint16 0.01 %; 0xFFFF = unknown → null
final class BlePressure { BlePressure(double pascal); double get pascal; }           // 0x2A6D uint32 0.1 Pa
// Encoders round to the field's resolution, half away from zero; a value outside the field's range
// (e.g. a temperature below −273.15 °C or above 327.67 °C) → RangeError in the constructor.

final class BleCurrentTime {                          // 0x2A2B
  BleCurrentTime({required BleDateTime dateTime, int? dayOfWeek, int fractions256 = 0,
      Set<BleTimeAdjustReason> adjustReasons = const {}});
  BleDateTime get dateTime;
  int? get dayOfWeek;                // 1 = Monday … 7 = Sunday (as DateTime.weekday); 0 on air = unknown → null
  int get fractions256;
  Set<BleTimeAdjustReason> get adjustReasons;
}
enum BleTimeAdjustReason { manualTimeUpdate, externalReferenceTimeUpdate, timeZoneChange, dstChange }

final class BleCscMeasurement {                        // 0x2A5B
  BleCscMeasurement({int? cumulativeWheelRevolutions, int? lastWheelEventTime,
      int? cumulativeCrankRevolutions, int? lastCrankEventTime});
  int? get cumulativeWheelRevolutions;   // uint32; present together with lastWheelEventTime
  int? get lastWheelEventTime;           // uint16, 1/1024 s units, wraps (raw on purpose)
  int? get cumulativeCrankRevolutions;   // uint16; present together with lastCrankEventTime
  int? get lastCrankEventTime;           // uint16, 1/1024 s units, wraps
}
final class BleRscMeasurement {                        // 0x2A53
  BleRscMeasurement({required double speedMetersPerSecond, required int cadence,
      double? strideLengthMeters, double? totalDistanceMeters, bool running = false});
  double get speedMetersPerSecond;   // uint16, 1/256 m/s
  int get cadence;                   // uint8, steps/min
  double? get strideLengthMeters;    // uint16, 0.01 m
  double? get totalDistanceMeters;   // uint32, 0.1 m
  bool get running;                  // flag bit 2: walking (false) / running (true)
}
final class BleBloodPressureMeasurement {              // 0x2A35
  BleBloodPressureMeasurement({required MedFloat systolic, required MedFloat diastolic,
      required MedFloat meanArterialPressure, required BleBloodPressureUnit unit,
      BleDateTime? timestamp, MedFloat? pulseRate, int? userId, int? measurementStatus});
  MedFloat get systolic; MedFloat get diastolic; MedFloat get meanArterialPressure; // NaN where not available
  BleBloodPressureUnit get unit;
  BleDateTime? get timestamp; MedFloat? get pulseRate;
  int? get userId;                   // 0xFF = unknown user (kept raw)
  int? get measurementStatus;        // uint16 bit field, raw (GSS)
}
enum BleBloodPressureUnit { mmHg, kPa }
final class BleGlucoseMeasurement {                    // 0x2A18
  BleGlucoseMeasurement({required int sequenceNumber, required BleDateTime baseTime, int? timeOffsetMinutes,
      MedFloat? concentration, BleGlucoseConcentrationUnit? unit, int? type, int? sampleLocation,
      int? sensorStatusAnnunciation, bool contextInformationFollows = false});
  int get sequenceNumber; BleDateTime get baseTime;
  int? get timeOffsetMinutes;        // sint16
  MedFloat? get concentration; BleGlucoseConcentrationUnit? get unit;  // with type + location, or all null
  int? get type;                     // low nibble, raw
  int? get sampleLocation;           // high nibble, raw
  int? get sensorStatusAnnunciation; // uint16 bit field, raw
  bool get contextInformationFollows; // flag bit 4: a Glucose Measurement Context will follow
  // concentration, unit, type and sampleLocation are all set or all null (else ArgumentError).
}
enum BleGlucoseConcentrationUnit { kgPerLiter, molPerLiter }
final class BleWeightMeasurement {                     // 0x2A9D
  BleWeightMeasurement({required double? weight, required BleWeightUnits units, BleDateTime? timestamp,
      int? userId, double? bmi, double? height});
  /// One flag sets both units: si = kg (0.005) and m (0.001); imperial = lb (0.01) and in (0.1).
  BleWeightUnits get units;
  double? get weight;                // 0xFFFF = measurement unsuccessful → null
  BleDateTime? get timestamp;
  int? get userId;                   // 0xFF = unknown user (kept raw)
  double? get bmi;                   // 0.1 kg/m²; bmi and height present together
  double? get height;
}
enum BleWeightUnits { si, imperial }
```

### 10.2 `package:one_ble_connect_testing` — central side — ADR-0009

Depends only on `one_ble_connect` and `one_ble_connect_platform_interface` (own packages, no
third-party dependency). `FakeBle` replaces the native side: it implements every central
`BlePlatform` method and event of T-201a and produces the same bridge shapes the native plugins do
(`PlatformErrorDetails` with code / nativeCode / nativeName / nativeDomain / permissions,
`PlatformAdapterState`, `misconfiguration`, `scanId`, handles, …). The real Dart core runs on top, so
app tests exercise the real queue, timeouts, filtering and error mapping.

**Time.** The fake reads time only from the core's injectable clock and schedules every delay with
`Timer`, so `fake_async` controls fake latencies and the core's timeouts, backoff and throttle
windows alike. Without `now` the clock is `DateTime.now`, which `fake_async` does **not** fake:
timers still run on fake time, but timestamps (`ScanResult.timestamp`, `BleLogRecord.time`,
`FakeCall.at`) are wall-clock. Recipe for fully fake time:
`fakeAsync((async) { FakeBle.install(now: () => async.getClock(DateTime(2026)).now()); … })`.

```dart
final class FakeBle {
  /// Registers the fake as BlePlatform.instance and resets the core singletons (BleAdapter,
  /// BleCentral, …: no sessions, no scan, capabilities and log level back to defaults), so each test
  /// starts clean. [now] and [random] are handed to the core: [now] is its clock, [random] drives
  /// reconnect jitter (seed it for exact backoff).
  /// [profile] null = FakeProfile.android34. [now] null = DateTime.now (see "Time").
  static FakeBle install({FakeProfile? profile, DateTime Function()? now, Random? random});
  /// Closes every fake link/scan, restores the previous platform and resets the singletons.
  static void uninstall();

  // ---- adapter and permissions ----
  /// Takes effect on the next getCapabilities (the core refreshes on poweredOn, B-LC-4).
  FakeProfile profile;
  /// Native radio state; a change is emitted on adapterStates. Default poweredOn.
  AdapterState nativeAdapterState;
  /// iOS profiles only (else StateError). The bridge has no `resetting` (the iOS plugin maps it to
  /// unknown, ios.md), so this emits what that plugin sends: unknown, then [then] after [after].
  void simulateIosResetting({AdapterState then = AdapterState.poweredOn,
      Duration after = const Duration(milliseconds: 100)});
  /// What checkPermissions reports for [nativeName], and what it becomes after requestPermissions
  /// ([afterRequest]; null = unchanged). Names are the profile's (Android 31+: BLUETOOTH_SCAN,
  /// BLUETOOTH_CONNECT, BLUETOOTH_ADVERTISE, and ACCESS_FINE_LOCATION — checked and requested only
  /// with scanForLocation: true, B-AD-6; Android ≤ 30: ACCESS_FINE_LOCATION; iOS:
  /// CBManagerAuthorization); another name → ArgumentError. Default: all granted.
  /// `overall` is derived the way the native plugins derive it (platform/android.md, ios.md).
  void setPermission(String nativeName, BlePermissionState state, {BlePermissionState? afterRequest});
  /// Non-null → overall `misconfigured` with this fix text (missing manifest entry / Info.plist key /
  /// target SDK < 31) on check, request and prepare.
  String? misconfiguration;
  bool locationServicesOn;           // default true; Android: see FakeProfile behaviours
  bool enableRequestAccepted;        // Android requestEnable dialog outcome (default true)

  // ---- peripherals ----
  void addPeripheral(VirtualPeripheral peripheral);
  void removePeripheral(DeviceId id);              // drops its link like going out of range
  List<VirtualPeripheral> get peripherals;

  // ---- native failures and timing ----
  /// The next [times] calls of [operation] fail as the OS would. [operation] is a BlePlatform
  /// method name from T-201a (ble_api.dart BleHostApi: "connect", "discoverServices",
  /// "readCharacteristic", "setNotifyMode", "startScan", "requestMtu", "createBond", …); an unknown
  /// name → ArgumentError. [device] limits it to calls for that device. [nativeDomain] is the
  /// namespace of [nativeCode] (ble_api.dart: "gatt", "scan", "status", "bond", "CBATTErrorDomain", …);
  /// null = the profile's domain: "gatt" on Android, "CBATTErrorDomain" on iOS (as in "ATT behaviour").
  void failNext(String operation, {required FakeErrorKind kind, int? nativeCode, String? nativeName,
      String? nativeDomain, int times = 1, List<String>? permissions, DeviceId? device});
  /// The running scan fails later, like Android onScanFailed: one error scan event with its scanId.
  /// [nativeDomain] null = the profile's scan domain: "scan" on Android, "CBErrorDomain" on iOS.
  void failScan({required FakeErrorKind kind, int? nativeCode, String? nativeName, String? nativeDomain});
  /// The next [times] completions of [operation] are delayed by [delay] (on top of the latency).
  void delayNext(String operation, Duration delay, {int times = 1, DeviceId? device});
  /// Every completion of [operation] is delayed by [latency] (default zero).
  void setLatency(String operation, Duration latency);

  List<FakeCall> get calls;          // recorded native calls, oldest first
  void clearCalls();
}
/// One member per PlatformErrorCode of the bridge, same names (a test keeps them in sync).
enum FakeErrorKind { notSupported, permissionDenied, poweredOff, misconfigured, timeout,
  connectionFailed, disconnected, gattError, notFound, busy, scanThrottled, resourceExhausted,
  advertiseDataTooLarge, invalidArgument, cancelled, unknown }
final class FakeCall { String get operation; List<Object?> get arguments; DateTime get at; }

/// Capabilities (api.md §2.1) plus the OS behaviours the fake reproduces for one platform version.
final class FakeProfile {
  static final FakeProfile android24, android30, android31, android33, android34, android36,
      ios13, ios17, ios18;
  bool get isAndroid; bool get isIos; int? get androidApi; String? get iosVersion;
  String get osVersion;              // "android 34" / "ios 18.0", as PlatformCapabilities.osVersion
  Object? capability(String name);   // §2.1 field name → value; unknown name → ArgumentError
  FakeMtuBehaviour get mtuBehaviour;
  int get osMaxMtu;                  // the MTU this OS version offers
  FakeScanThrottle get nativeScanThrottle;
  bool get readCompletesWithNotification;
  /// [capabilities]: keys are §2.1 field names, values of the §2.1 type (bool, int?, Set<BleUuid>?);
  /// an unknown key or a wrong type → ArgumentError. A map (not one parameter per field) so null
  /// values can be set and fields added by T-201b/T-201c need no signature change.
  FakeProfile copyWith({Map<String, Object?> capabilities = const {}, FakeMtuBehaviour? mtuBehaviour,
      int? osMaxMtu, FakeScanThrottle? nativeScanThrottle, bool? readCompletesWithNotification});
}
enum FakeMtuBehaviour {
  perRequest,        // Android < 34: requestMtu(d) negotiates min(d, osMaxMtu, peer maxMtu)
  android34Once,     // Android 34+: 517 negotiated on the first request, later requests return the current MTU
  iosAutomatic,      // iOS: min(osMaxMtu, peer maxMtu) right after connect; maxWriteLength(withoutResponse) = mtu − 3; no exchange on requestMtu
}
enum FakeScanThrottle {
  none,              // iOS
  silent,            // Android default: a 6th start within 30 s succeeds but reports nothing
  error,             // a 6th start within 30 s fails later with SCAN_FAILED_SCANNING_TOO_FREQUENTLY (scan domain, 6)
}

/// A scripted remote device for the central role.
final class VirtualPeripheral {
  VirtualPeripheral({required DeviceId id, String? name /* OS-cached GAP name */, int rssi = -60,
      VirtualAdvertisement advertisement = const VirtualAdvertisement(),
      List<VirtualService> services = const [], int maxMtu = 517});
  /// OBC-CONF (conformance.md "Peer"), attribute for attribute, with its control point. The command
  /// encoding is defined once in packages/conformance and shared with the Bumble peer script.
  factory VirtualPeripheral.conformancePeer({DeviceId id = const DeviceId('fake-obc-conf')});

  DeviceId get id;
  int rssi;
  int maxMtu;
  VirtualAdvertisement advertisement;   // used from the next report on
  /// false → not reported by scans; connect(id) stays pending until the core's timeout or
  /// cancelConnect. Same for a removed or never-added id, and for a non-connectable advertisement.
  bool advertising = true;
  /// Connected to the OS by "another app": listed by systemConnectedDevices (iOS: only when one of
  /// its services is in withServices); a change emits a system connection event where the profile
  /// supports them (iOS 13+; Android needs a CDM association → ADR-0010).
  bool systemConnected = false;
  /// Android bond record. bondedDevices() lists every added peripheral with bonded == true.
  bool bonded = false;
  FakeBondOutcome bondOutcome = FakeBondOutcome.bonded;   // what createBond does
  bool get connected;

  List<VirtualService> get services;
  /// Replaces the database; when connected, emits services changed where the profile has
  /// servicesChangedEvent (handles of removed attributes then fail notFound).
  void setServices(List<VirtualService> services);
  /// First characteristic [uuid] in the [serviceIndex]th service [service]; StateError if missing.
  VirtualCharacteristic characteristic(BleUuid service, BleUuid uuid, {int serviceIndex = 0, int index = 0});
  /// Peer-initiated drop with this HCI reason (nativeCode of the disconnected event).
  void disconnect({int reason = 0x13});
}
enum FakeBondOutcome {
  bonded,            // bonding → bonded; `bonded` becomes true
  fallsBackToNone,   // bonding → none (core: BleGattError(isSecurity, insufficientAuthentication))
  noAnswer,          // bonding, then nothing (core: BleTimeout(bond))
}

/// What the virtual peripheral advertises. Reuses AdvertiseData for both parts.
final class VirtualAdvertisement {
  const VirtualAdvertisement({
    AdvertiseData advertisingData = const AdvertiseData(),  // Flags 0x06 are prepended
    AdvertiseData? scanResponse,
    List<BleUuid> solicitedServiceUuids = const [],  // in the scan response if there is one, else in the advertising data
    int txPowerLevel = 0,                            // value of the tx power AD where includeTxPower is set
    bool connectable = true,
    bool extended = false,
    AdvertisementPhy primaryPhy = AdvertisementPhy.le1M,
    AdvertisementPhy secondaryPhy = AdvertisementPhy.none,
    String? address,                                 // public address, for ScanFilter.address (Android)
    Duration interval = const Duration(milliseconds: 100), // one scan report per interval while scanning
  });
}
// Reported scan results merge both parts (the conformance scans are active). rawBytes =
// encodeAdvertisingData(advertising part) followed by encodeAdvertisingData(scan response part, no
// flags), where the profile has rawAdvertisementBytes; else null.

final class VirtualService {
  VirtualService({required BleUuid uuid, bool primary = true,
      List<VirtualCharacteristic> characteristics = const [], List<VirtualService> included = const []});
}
final class VirtualCharacteristic {
  VirtualCharacteristic({
    required BleUuid uuid,
    required CharacteristicProperties properties,
    GattPermissions permissions = const GattPermissions(read: true, write: true),
    List<int> value = const [],
    List<VirtualDescriptor> descriptors = const [],   // a CCCD is added when notify or indicate is set
    FutureOr<List<int>> Function()? onRead,           // default: returns `value`
    FutureOr<void> Function(Uint8List value, bool withResponse)? onWrite, // default: stores into `value`
    FutureOr<void> Function(SubscribeMode? mode)? onCccdWrite,  // notify/indicate on enable, null on disable
  });
  Uint8List value;
  SubscribeMode? get subscription;   // current CCCD state of the connected central
  /// Sends [value] (default: `value`) as notification or indication per the CCCD; dropped when not
  /// subscribed. Called inside onCccdWrite, it reaches the core **before** the CCCD write completes
  /// (gatt.subscribe.beforeCccd). With readCompletesWithNotification, it also completes a pending
  /// read of this characteristic (B-GR-2).
  void notify([List<int>? value]);
}
final class VirtualDescriptor {
  VirtualDescriptor({required BleUuid uuid, GattPermissions permissions = const GattPermissions(read: true),
      List<int> value = const []});
  Uint8List value;
}
/// Thrown from onRead / onWrite: the fake answers with this ATT error.
final class VirtualAttError implements Exception {
  const VirtualAttError(this.status);
  final GattStatus status;
}
```

**ATT behaviour of a virtual peripheral.** Read without the read property or permission →
`readNotPermitted`; write without write permission → `writeNotPermitted`; a value over 512 bytes →
`invalidAttributeLength`; `encryptedRead` / `encryptedWrite` while `bonded` is false →
`insufficientAuthentication`; a `VirtualAttError` → its status. The fake reports these as
`gattError` with the ATT code as nativeCode and the profile's domain ("gatt" on Android,
"CBATTErrorDomain" on iOS). Long reads and long writes are whole-value operations on the bridge, so
the virtual peripheral sees and returns whole values. Android reliable writes are buffered and
applied on execute, dropped on abort. `CharacteristicProperties` cannot express broadcast,
authenticated signed writes or extended properties (its constructor is const and client-side flags
come from discovery); virtual characteristics never report them — accepted, no scenario needs them.

**OS behaviours each profile drives.**

| Behaviour | Profiles |
|---|---|
| Capabilities: every §2.1 field per platform/android.md §7 and ios.md §7 (e.g. `servicesChangedEvent` false on `android30`) | all |
| MTU: `perRequest` (Android < 34), `android34Once` (Android 34+, B-MTU-1), `iosAutomatic` (iOS formula) | per platform |
| Native scan throttle: `silent` by default, `error` on request (`scan.throttle.native`) | Android |
| Scans need location services (no results while `locationServicesOn` is false; `overall` `locationServicesOff`) | Android ≤ 30; Android 31+ only with `scanForLocation: true` |
| Explicit indicate on a notify+indicate characteristic: the fake enables notify, as CoreBluetooth would — so only the core's up-front `BleNotSupported` (B-NT-2) gives the right result | iOS |
| Read / notification share a callback (B-GR-2): opt-in `readCompletesWithNotification` (default false, so tests stay deterministic) | iOS |
| iBeacon manufacturer data (0x004C, 02 15) withheld from scan results | iOS |
| Bond state `unknown`; `createBond`, `removeBond`, `bondedDevices` → notSupported | iOS |
| `removeBond` supported (association assumed in the central fake; the "no CDM association → `BleNotSupported`" branch needs ADR-0010) | Android 36 |
| `startSystemConnectionEvents` → notSupported (no CDM association in the central fake) | Android |
| ATT error domain "gatt" vs "CBATTErrorDomain" | per platform |

### 10.3 Peripheral role, L2CAP, background and accessory fakes — placeholder

The virtual central (connect, read/write incl. offsets and prepared writes, iOS batches,
subscribe, pairing), the fake GATT server and advertising, L2CAP client and server, background
scan, restoration, foreground service and the accessory picker (incl. CDM associations) get their
own addendum and ADR-0010, written and approved before T-215b starts.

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

## 13. Decisions (approved at G1, 2026-12-10, as proposed)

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
