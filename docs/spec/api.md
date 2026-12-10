# one_ble_connect — Public API specification

Status: **draft for G1** · Task: T-103 · Inputs: PLAN.md §2 and Appendix A, `platform/android.md` (T-101),
`platform/ios.md` (T-102). Behaviour (ordering, timeouts, cancellation, disconnect) lives in `behavior.md`.

This is the contract for `package:one_ble_connect`. Every public class, method, stream and error is
listed here. Anything not listed is not public. Signatures are Dart; bodies are omitted.
Decisions still open for the maintainer are marked **[D-n]** and collected in §13.

---

## 0. Design rules

1. **Four entry points**, all singletons: `BleAdapter` (radio, permissions, capabilities, logs),
   `BleCentral` (scan, connect), `BlePeripheral` (GATT server, advertising), `BleAccessories`
   (system pairing UI). Connected-device work happens on a `BleSession`.
2. **One API for all six platforms.** Where a platform cannot do something, the call throws
   `BleNotSupported` and `capabilities` reports it. **No silent no-ops** (PLAN §2) — with one named
   exception class, *hints* (§0.6).
3. **Plain `Future` and `Stream`.** No other async library. Broadcast streams unless stated.
4. **Typed errors.** Every failure is a subclass of the sealed `BleException` (§11).
5. **Opaque device identity.** `DeviceId` is a platform-defined string: a MAC address on Android,
   a per-app UUID on iOS. Apps must not parse it.
6. **Hints vs requirements.** A small, named set of options are *hints* the OS may ignore
   (scan mode, connection priority on platforms that negotiate it themselves). Hints never throw;
   `capabilities` says whether they are honoured. Everything else is a requirement and throws
   `BleNotSupported` when it cannot be met. **[D-5]**
7. **Bytes are `Uint8List`** on output; inputs accept `List<int>` and are copied.
8. **Per-device operation queue.** All GATT operations on one session are serialised by the core
   layer (Android allows one outstanding GATT operation per connection; iOS order is easier to reason
   about the same way). Different sessions run in parallel.

---

## 1. Identifiers and UUIDs

```dart
/// Opaque, platform-defined device identifier. Stable for the same app and device
/// (iOS: may change after the app is reinstalled — see platform/ios.md §3.2).
extension type const DeviceId(String value) {}

/// A Bluetooth UUID. Always stored as the full 128-bit form, lower-case.
final class BleUuid implements Comparable<BleUuid> {
  factory BleUuid.parse(String text);        // "180d", "0000180d-...", "6E400001-..."
  factory BleUuid.short(int value);           // 16- or 32-bit SIG alias on the base UUID
  factory BleUuid.fromBytes(List<int> bytes); // 2, 4 or 16 bytes, little-endian as on air
  String get value;                           // canonical 36-char form
  int? get shortValue;                        // 16/32-bit alias if on the Bluetooth base UUID
  Uint8List toBytes({bool shortest = true});  // little-endian
  String? get name;                           // SIG assigned name, from the helpers library
}
```

---

## 2. `BleAdapter` — radio, permissions, capabilities, logs

```dart
final class BleAdapter {
  static BleAdapter get instance;

  /// Current radio state and every change. Emits the current value first.
  Stream<AdapterState> get states;
  Future<AdapterState> get state;

  /// What this device + OS version can do (§2.2). Cached after the first call; refreshed when the
  /// adapter turns on (some Android checks are only valid while on).
  Future<BleCapabilities> capabilities();

  /// Permission status for the roles the app will use. Never shows UI.
  Future<BlePermissionStatus> checkPermissions({Set<BleRole> roles = const {BleRole.central}});

  /// Shows the OS permission UI where the platform has one (Android runtime permissions).
  /// iOS has no request API: the prompt appears on first Bluetooth use; this call triggers that
  /// first use and waits for the answer.
  Future<BlePermissionStatus> requestPermissions({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false, // Android: app derives physical location from scans [D-2]
  });

  /// One call for apps: check → request → report radio state.
  Future<BleReadiness> prepare({
    Set<BleRole> roles = const {BleRole.central},
    bool scanForLocation = false,
  });

  /// Asks the user to turn Bluetooth on (Android system dialog). Returns true if it is on afterwards.
  /// iOS, macOS: throws BleNotSupported (no API). There is no enable()/disable(). [D-3]
  Future<bool> requestEnable();

  /// Opens the OS Bluetooth or app settings page where supported.
  Future<void> openSettings({BleSettingsPage page = BleSettingsPage.bluetooth});

  /// Structured log stream (§12). Off below [logLevel].
  Stream<BleLogRecord> get logs;
  BleLogLevel logLevel = BleLogLevel.warning;
}

enum BleRole { central, peripheral }

enum AdapterState { unknown, unsupported, unauthorized, poweredOff, turningOn, poweredOn, turningOff }

enum BleReadiness { ready, permissionDenied, permissionPermanentlyDenied, poweredOff, unsupported,
                    misconfigured /* missing Info.plist key / manifest entry / target SDK [D-1] */ }

final class BlePermissionStatus {
  BleReadiness get overall;
  Map<String, BlePermissionState> get details; // native names, e.g. "BLUETOOTH_SCAN"
}
enum BlePermissionState { granted, denied, permanentlyDenied, notRequired, restricted }
enum BleSettingsPage { bluetooth, app }
```

### 2.2 `BleCapabilities`

Every field is reported at runtime; `null` means "the platform does not say" (e.g. Android max
connections). Field list (values per platform in `platform/*.md` §7):

| Group | Fields |
|---|---|
| Roles | `central`, `peripheral` |
| Adapter | `requestEnable` |
| Scan | `scanFilterAddress`, `scanFilterNativeName`, `scanFilterNativeManufacturerData`, `scanModeHonoured`, `extendedAdvertisingScan`, `codedPhyScan`, `rawAdvertisementBytes`, `backgroundScan`, `backgroundScanRequiresServiceFilter` |
| Connection | `maxConnections` (int?), `systemAutoReconnect`, `connectionPriority`, `phy2M`, `phyCoded`, `mtuRequest`, `connectionRssi`, `connectionParametersEvent` |
| GATT | `reliableWrite`, `servicesChangedEvent`, `clearGattCache`, `subscribeModeChoice` |
| Security | `bond`, `removeBond`, `bondedDeviceList`, `bondLossEvent` |
| L2CAP | `l2capClient`, `l2capServer`, `l2capChoosePsm` |
| Background | `stateRestoration`, `connectionEvents`, `devicePresenceObservation` |
| Accessory UI | `accessoryPairingUi` |
| Peripheral | `gattServer`, `serverDescriptorTypes` (Set<BleUuid>? — null = any), `centralConnectionEvents`, `indicationConfirmation`, `advertising`, `advertiseManufacturerData`, `advertiseServiceData`, `advertiseScanResponse`, `extendedAdvertising`, `periodicAdvertising`, `maxAdvertisingSets` (int?), `maxLegacyAdvertisingPayloadBytes`, `maxExtendedAdvertisingDataBytes` (int?) |

---

## 3. `BleCentral` — scanning and connecting

```dart
final class BleCentral {
  static BleCentral get instance;

  /// Starts a scan. Cancelling the subscription stops it. One scan at a time per app:
  /// a second scan() while one runs emits BleScanInProgress and closes. [behavior.md §scan]
  Stream<ScanResult> scan({
    List<ScanFilter> filters = const [],     // OR between filters, AND inside one filter
    ScanOptions options = const ScanOptions(),
    Duration? timeout,                       // stream closes normally at timeout
  });

  /// True while a scan runs; emits on change.
  Stream<bool> get isScanning;

  /// Connects and returns a session that owns this device's operation queue.
  Future<BleSession> connect(DeviceId id, {ConnectOptions options = const ConnectOptions()});

  /// Sessions currently open in this app.
  List<BleSession> get sessions;

  /// Devices connected to the OS (by any app) that advertise/offer [withServices].
  /// iOS requires a non-empty service list.
  Future<List<BleDevice>> systemConnectedDevices({required List<BleUuid> withServices});

  /// Android: bonded LE devices. iOS/macOS: throws BleNotSupported.
  Future<List<BleDevice>> bondedDevices();

  /// Looks up devices this app has seen before, by id, without scanning.
  Future<List<BleDevice>> knownDevices(List<DeviceId> ids);

  /// System-wide connect/disconnect events for matching peers (iOS 13+ registerForConnectionEvents;
  /// Android: not available → BleNotSupported unless a CDM association exists [D-14]).
  Stream<SystemConnectionEvent> systemConnectionEvents({List<BleUuid> services, List<DeviceId> ids});

  /// Background scanning that survives the app being suspended/killed (Phase 5). See §9.
  BleBackgroundScanner get background;
}

final class ScanFilter {
  const ScanFilter({
    this.services = const [],        // native on every platform
    this.name,                       // exact local name
    this.namePrefix,                 // Dart-side filtering everywhere
    this.manufacturerId, this.manufacturerData, this.manufacturerDataMask,
    this.serviceData,                // Map<BleUuid, List<int>?> — null value = presence only
    this.deviceIds = const [],       // cross-platform "only these devices" [D-6]
    this.address,                    // Android public MAC only; BleNotSupported elsewhere [D-6]
  });
}

final class ScanOptions {
  const ScanOptions({
    this.mode = ScanMode.balanced,   // hint [D-5]
    this.allowDuplicates = false,    // false: one result per device per [duplicateWindow]
    this.duplicateWindow,            // Dart-side de-dup window when allowDuplicates is false
    this.legacyOnly = false,         // Android 26+: false also receives extended advertising
    this.phy = ScanPhy.all,          // Android 26+ requirement when not .all
    this.throttleGuard = const ScanThrottleGuard(), // Android: start/stop budget [D-7]
  });
}
enum ScanMode { lowPower, balanced, lowLatency, opportunistic }
enum ScanPhy { all, le1M, leCoded }

final class ScanThrottleGuard {
  const ScanThrottleGuard({this.maxStarts = 5, this.window = const Duration(seconds: 30),
                           this.onExceeded = ThrottleAction.wait});
}
enum ThrottleAction { wait, fail }   // fail → BleScanThrottled(retryAfter)

final class ScanResult {
  DeviceId get deviceId;
  String? get name;                  // advertised local name, else OS-cached name
  int get rssi;
  Advertisement get advertisement;
  DateTime get timestamp;
}

final class Advertisement {
  String? get localName;
  List<BleUuid> get serviceUuids;
  List<BleUuid> get solicitedServiceUuids;
  Map<int, Uint8List> get manufacturerData;   // company id → payload
  Map<BleUuid, Uint8List> get serviceData;
  int? get txPowerLevel;
  bool? get connectable;                       // null when the OS does not say
  Uint8List? get rawBytes;                     // Android only; null on iOS (capabilities.rawAdvertisementBytes)
  AdvertisementPhy? get primaryPhy, secondaryPhy; // Android 26+ when known
}

final class BleDevice {
  DeviceId get id;
  String? get name;
}

final class SystemConnectionEvent { DeviceId get id; bool get connected; }
```

### 3.1 `ConnectOptions`

```dart
final class ConnectOptions {
  const ConnectOptions({
    this.timeout = const Duration(seconds: 15),   // ours; iOS/Android-autoConnect never time out
    this.reconnect = ReconnectPolicy.none,
    this.requestMtu = true,      // Android: request 517 after connect; no-op elsewhere [D-4]
    this.discoverOnConnect = true,
    this.transport = ConnectTransport.le,
  });
}

/// How a session behaves after an unexpected disconnect. [D-10]
sealed class ReconnectPolicy {
  static const none = ...;
  /// Dart-driven: new direct connect attempts with exponential backoff and jitter.
  const factory ReconnectPolicy.backoff({int? maxAttempts, Duration initial, Duration max, double factor});
  /// OS-driven: Android autoConnect=true, iOS pending connect (iOS 17+ EnableAutoReconnect when
  /// available). No timeout; waits until the device returns or the session is closed.
  const factory ReconnectPolicy.system();
}
```

---

## 4. `BleSession` — one connected device

```dart
final class BleSession {
  DeviceId get deviceId;

  /// Emits the current state first. A closed session emits `closed` and completes.
  Stream<SessionState> get states;
  SessionState get state;

  /// Closes the link and the session. Pending operations fail with BleDisconnected.
  /// Safe to call more than once.
  Future<void> disconnect();

  // ---- discovery ----
  Future<GattDatabase> discover({bool refresh = false}); // refresh: Android clears nothing (no API) — rediscovers
  GattDatabase? get gatt;                                  // last discovery result
  Stream<void> get servicesChanged;                        // BleNotSupported on listen where unavailable [D-9]

  // ---- GATT client (all queued, all accept a per-call timeout) ----
  Future<Uint8List> read(GattCharacteristic c, {Duration? timeout});
  Future<void> write(GattCharacteristic c, List<int> value,
                     {WriteType type = WriteType.withResponse, Duration? timeout});

  /// Writes any number of bytes, chunked to the current MTU, with flow control for
  /// withoutResponse (Android onCharacteristicWrite pacing / iOS canSendWriteWithoutResponse).
  Future<void> writeLarge(GattCharacteristic c, List<int> value,
                          {WriteType type = WriteType.withoutResponse, int? chunkSize,
                           void Function(int sent, int total)? onProgress});

  /// Subscribes (writes the CCCD). Cancelling the stream unsubscribes when no listener remains.
  Stream<Uint8List> subscribe(GattCharacteristic c, {SubscribeMode mode = SubscribeMode.auto});

  Future<Uint8List> readDescriptor(GattDescriptor d, {Duration? timeout});
  Future<void> writeDescriptor(GattDescriptor d, List<int> value, {Duration? timeout}); // CCCD → BleInvalidArgument (use subscribe)

  /// Groups writes into one atomic prepare/execute transaction. Android only. [behavior.md]
  Future<T> reliableWrite<T>(Future<T> Function(ReliableWriteTransaction tx) body);

  // ---- link ----
  int get mtu;                         // current ATT MTU (iOS: derived from maximumWriteValueLength + 3)
  Stream<int> get mtuChanges;
  /// Requests [desired]; returns the negotiated MTU, which may differ (Android 34+ always negotiates
  /// 517 once). iOS: returns the current MTU without a request. [D-4]
  Future<int> requestMtu([int desired = 517]);
  int maxWriteLength(WriteType type);

  Future<int> readRssi();
  Future<void> requestConnectionPriority(ConnectionPriority p); // hint on Android; BleNotSupported on iOS [D-5]
  Future<void> setPreferredPhy({Set<BlePhy> tx, Set<BlePhy> rx, CodedPhyOption coded});
  Future<PhyInfo> readPhy();
  Stream<ConnectionParameters> get connectionParameters; // Android 37.2+ only

  // ---- security ----
  BondState get bondState;
  Stream<BondState> get bondStates;
  Future<BondState> bond();            // Android createBond; iOS BleNotSupported (OS-driven) [D-11]
  Future<void> removeBond();           // Android 36+ with CDM association only

  // ---- L2CAP ----
  Future<L2capChannel> openL2cap(int psm, {bool secure = true});
}

enum SessionState { connecting, connected, disconnecting, reconnecting, closed }
enum WriteType { withResponse, withoutResponse }
enum SubscribeMode { auto /* notify if supported, else indicate */, notify, indicate }
enum ConnectionPriority { balanced, high, lowPower }
enum BlePhy { le1M, le2M, leCoded }
enum CodedPhyOption { noPreference, s2, s8 }
enum BondState { none, bonding, bonded }
final class PhyInfo { BlePhy get tx; BlePhy get rx; }
final class ConnectionParameters { Duration get interval; int get latency; Duration get supervisionTimeout; }

final class ReliableWriteTransaction {
  Future<void> write(GattCharacteristic c, List<int> value);
}
```

### 4.1 GATT model (immutable snapshots)

```dart
final class GattDatabase {
  List<GattService> get services;
  GattService? service(BleUuid uuid);                       // first match
  GattCharacteristic characteristic({required BleUuid service, required BleUuid id}); // throws BleGattNotFound
}
final class GattService {
  BleUuid get uuid; bool get isPrimary; int get instanceId;
  List<GattCharacteristic> get characteristics; List<GattService> get includedServices;
}
final class GattCharacteristic {
  BleUuid get uuid; BleUuid get serviceUuid; int get instanceId;
  CharacteristicProperties get properties; List<GattDescriptor> get descriptors;
}
final class GattDescriptor { BleUuid get uuid; GattCharacteristic get characteristic; }
final class CharacteristicProperties {
  bool get read, write, writeWithoutResponse, notify, indicate, authenticatedSignedWrites, broadcast, extendedProperties;
}
```

Handles are valid only for the session and discovery that produced them; using one after a
disconnect or rediscovery throws `BleGattNotFound` (iOS invalidates all handles on disconnect).

---

## 5. L2CAP

```dart
final class L2capChannel {
  int get psm;
  DeviceId get peer;
  Stream<Uint8List> get input;          // single-subscription; closes when the channel closes
  Future<void> write(List<int> data);   // completes when accepted by the OS stream (flow-controlled)
  Future<void> close();
}
```

---

## 6. `BlePeripheral` — GATT server and advertising

```dart
final class BlePeripheral {
  static BlePeripheral get instance;

  Future<void> addService(GattServiceDefinition service);  // resolves after the OS confirms
  Future<void> removeService(BleUuid uuid);
  Future<void> clearServices();

  /// Starts one advertising set. Several concurrent sets need capabilities.maxAdvertisingSets > 1.
  Future<AdvertisingSet> advertise(AdvertiseData data, {
    AdvertiseData? scanResponse,       // BleNotSupported on iOS (OS puts the name there itself)
    AdvertiseOptions options = const AdvertiseOptions(),
  });

  Stream<GattReadRequest> get readRequests;
  Stream<GattWriteRequest> get writeRequests;     // includes prepared/long writes, delivered whole
  Stream<SubscriptionChange> get subscriptions;
  List<BleCentralPeer> subscribers(GattCharacteristicDefinition c);
  Stream<CentralConnectionEvent> get centralConnections; // Android only [D-14]

  /// Sends a notification or indication to subscribed centrals (all, or [to]).
  /// Completes when the OS has accepted it ("queued"); with confirm:true waits for the
  /// indication confirmation where the platform reports it (Android). [D-12]
  Future<void> notify(GattCharacteristicDefinition c, List<int> value,
                      {List<BleCentralPeer>? to, bool confirm = false});

  /// iOS: setDesiredConnectionLatency. Android: BleNotSupported.
  Future<void> setDesiredConnectionLatency(BleCentralPeer peer, PeripheralLatency latency);

  Future<L2capServer> publishL2cap({bool secure = true}); // PSM chosen by the OS on both platforms
}

final class GattServiceDefinition {
  GattServiceDefinition({required BleUuid uuid, bool primary = true,
                         List<GattCharacteristicDefinition> characteristics, List<GattServiceDefinition> included});
}
final class GattCharacteristicDefinition {
  GattCharacteristicDefinition({required BleUuid uuid, required CharacteristicProperties properties,
      required GattPermissions permissions, List<int>? staticValue,   // static values are read-only
      List<GattDescriptorDefinition> descriptors});
}
final class GattDescriptorDefinition { GattDescriptorDefinition({required BleUuid uuid, List<int>? value, required GattPermissions permissions}); }
final class GattPermissions { const GattPermissions({bool read, bool write, bool encryptedRead, bool encryptedWrite}); }

final class GattReadRequest {
  BleCentralPeer get central; GattCharacteristicDefinition get characteristic; int get offset;
  void respond(List<int> value);              // exactly one respond/fail per request
  void fail(GattStatus status);
}
final class GattWriteRequest {
  BleCentralPeer get central; GattCharacteristicDefinition get characteristic;
  Uint8List get value; bool get responseNeeded;
  void respond(); void fail(GattStatus status);
}
final class SubscriptionChange { BleCentralPeer get central; GattCharacteristicDefinition get characteristic; bool get subscribed; }
final class BleCentralPeer { DeviceId get id; int get maxUpdateLength; }
final class CentralConnectionEvent { BleCentralPeer get central; bool get connected; }

final class AdvertiseData {
  const AdvertiseData({String? localName, List<BleUuid> serviceUuids,
      Map<int, List<int>> manufacturerData, Map<BleUuid, List<int>> serviceData,
      bool includeTxPower = false});
  // iOS: only localName + serviceUuids; anything else → BleNotSupported.
}
final class AdvertiseOptions {
  const AdvertiseOptions({bool connectable = true, bool discoverable = true,
      AdvertiseInterval interval = AdvertiseInterval.balanced, AdvertiseTxPower txPower = AdvertiseTxPower.medium,
      bool extended = false, BlePhy primaryPhy = BlePhy.le1M, BlePhy secondaryPhy = BlePhy.le1M,
      PeriodicAdvertising? periodic, Duration? timeout});
}
final class AdvertisingSet { Future<void> stop(); Future<void> update(AdvertiseData data, {AdvertiseData? scanResponse}); }
final class L2capServer { int get psm; Stream<L2capChannel> get channels; Future<void> close(); }
enum GattStatus { success, readNotPermitted, writeNotPermitted, insufficientAuthentication,
                  requestNotSupported, invalidOffset, insufficientAuthorization,
                  invalidAttributeLength, insufficientEncryption, unlikelyError }
```

---

## 7. `BleAccessories` — system pairing UI (Phase 5)

```dart
final class BleAccessories {
  static BleAccessories get instance;
  /// Android: CompanionDeviceManager association dialog (26+).
  /// iOS 18+: AccessorySetupKit picker (needs Info.plist declarations).
  Future<PairedAccessory?> pick(AccessoryRequest request);   // null if the user cancels
  Future<List<PairedAccessory>> list();
  Future<void> remove(PairedAccessory accessory);
}
final class AccessoryRequest {
  const AccessoryRequest({List<BleUuid> services, String? namePrefix, int? manufacturerId,
      List<int>? manufacturerData, String? displayName /* iOS */, bool singleDevice = true});
}
final class PairedAccessory { DeviceId get deviceId; String? get displayName; String get platformId; }
```

---

## 8. State restoration and background (Phase 5) — shape only

Detailed in `behavior.md §background`. Public surface:

```dart
final class BleBackgroundScanner {
  /// Android 26+: PendingIntent scan delivered even if the app is killed.
  /// iOS: requires bluetooth-central background mode and non-empty services.
  Future<void> start({required List<ScanFilter> filters, required BackgroundScanCallback callback});
  Future<void> stop();
}
/// Top-level or static function, run in a background isolate on cold start. [D-13]
typedef BackgroundScanCallback = Future<void> Function(List<ScanResult> results);

final class BleRestoration {
  static BleRestoration get instance;
  /// Opt in at app start (before runApp) so the iOS managers are created with a restore id.
  /// Android: no OS restoration; reconnects BleSessions with ReconnectPolicy.system via an optional
  /// foreground service [D-11b].
  Future<void> enable({String id = 'one_ble_connect'});
  /// Sessions and subscriptions the OS restored; replayed once when the Dart side attaches.
  Stream<RestoredState> get restored;
}
```

---

## 9. Helpers (pure Dart, tree-shaken)

`package:one_ble_connect/helpers.dart`: `BleUuids` (SIG assigned numbers), `AdvertisementParser`
(raw AD structures → `Advertisement`), `IBeacon`/`Eddystone`/`AltBeacon` parsers,
`ByteReader`/`ByteWriter` (little/big endian, SFLOAT/FLOAT, UTF-8), profile codecs
(`BatteryLevel`, `DeviceInformation`, `HeartRateMeasurement`, `EnvironmentalSensing`, …).
Full list in the Phase 2 task files.

---

## 10. Testing (`package:one_ble_connect_testing`)

`FakeBle.install()` replaces the platform with an in-memory backend. `VirtualPeripheral` scripts a
device: advertisement, GATT database, read/write handlers, notification streams, failures
(disconnect now, GATT error, delay). `FakeBle.setCapabilities(...)` simulates platform limits.
Same `BleException`s as real platforms.

---

## 11. Errors

```dart
sealed class BleException implements Exception {
  String get message; String? get nativeCode; Object? get nativeDetails; // raw platform status [Q9]
}
final class BleNotSupported extends BleException { String get feature; String? get reason; }
final class BlePermissionDenied extends BleException { List<String> get permissions; bool get permanent; }
final class BlePoweredOff extends BleException {}
final class BleMisconfigured extends BleException { String get fix; } // missing manifest/Info.plist/target SDK
final class BleTimeout extends BleException { Duration get after; String get operation; }
final class BleDisconnected extends BleException { DeviceId get id; int? get status; }
final class BleConnectionFailed extends BleException { DeviceId get id; int? get status; }
final class BleGattError extends BleException { GattStatus? get status; int get rawStatus; bool get isSecurity; }
final class BleGattNotFound extends BleException { String get what; }
final class BleBusy extends BleException {}                 // transient, retried by the core first
final class BleScanInProgress extends BleException {}
final class BleScanThrottled extends BleException { Duration get retryAfter; }
final class BleResourceExhausted extends BleException {}    // out of scanners / advertisers / connections
final class BleAdvertiseDataTooLarge extends BleException { int get maxBytes; }
final class BleInvalidArgument extends BleException {}
final class BleCancelled extends BleException {}            // the caller cancelled (e.g. session closed)
final class BleUnknownError extends BleException {}
```

---

## 12. Logging

```dart
enum BleLogLevel { trace, debug, info, warning, error, off }
final class BleLogRecord {
  DateTime get time; BleLogLevel get level; String get category; // "scan", "gatt", "native.android", …
  String get message; DeviceId? get deviceId; Object? get error;
}
```
No telemetry. Nothing leaves the device.

---

## 13. Decisions for the maintainer (G1)

| # | Decision | Proposal |
|---|---|---|
| D-1 | Minimum Android **app target SDK** | 31. Older targets get `BleReadiness.misconfigured`. (Manifest caps `maxSdkVersion=30` on legacy permissions otherwise break target ≤30 apps on 31+ devices.) |
| D-2 | Location on Android | Merge `BLUETOOTH_SCAN` with `neverForLocation` by default; apps that need location-derived scanning pass `scanForLocation: true` and override the manifest (documented). |
| D-3 | Turning Bluetooth on/off | No `enable()`/`disable()`. Only `requestEnable()` (Android dialog). |
| D-4 | MTU | `requestMtu()` returns the negotiated value, never promises the request. Android requests 517 automatically after connect (`ConnectOptions.requestMtu`). iOS returns the current MTU. |
| D-5 | Hints | `ScanMode` and `ConnectionPriority` on Android are hints. On iOS `requestConnectionPriority` throws `BleNotSupported` (no API). Non-default `ScanMode` on iOS is ignored and reported by `capabilities.scanModeHonoured=false`. This is the only deliberate exception to "no silent no-ops". |
| D-6 | Address filter | `ScanFilter.deviceIds` is the portable filter. `ScanFilter.address` is Android-only and throws elsewhere. |
| D-7 | Android scan throttle | Guard on by default: 5 starts / 30 s; default action `wait` (delay the start). |
| D-8 | Dart-side scan filtering | Name prefix, manufacturer data and service data are filtered in Dart on iOS (native only for service UUIDs). In the background on iOS only service-UUID filters work; others throw at `background.start`. |
| D-9 | Streams a platform cannot produce | Throw `BleNotSupported` on `listen` (e.g. `servicesChanged` on Android < 31). |
| D-10 | Reconnect | Default `ReconnectPolicy.none`. Offer `backoff` (Dart, portable) and `system` (OS-level). |
| D-11 | Bonding | `bond()` on Android only; iOS throws (pairing is OS-driven when an encrypted attribute is touched — documented recipe). (b) Plugin ships an **optional** `connectedDevice` foreground service for Android background connections, configured from Dart. |
| D-12 | `notify()` completion | Completes when queued by the OS; `confirm: true` waits for indication confirmation on Android, throws on iOS. Values longer than a central's `maxUpdateLength` throw `BleInvalidArgument` (never silently truncated). |
| D-13 | Background entry point | Headless Dart callback (registered callback handle, background isolate) for background scan results and restored events — not store-and-replay. |
| D-14 | Connection events | `BleCentral.systemConnectionEvents` (iOS 13+; Android only for CDM-associated devices). `BlePeripheral.centralConnections` Android-only. PLAN §2 "connection events" row becomes Android ✅ / iOS ❌ for the peripheral role. |
| D-15 | Platform matrix | Adopt the corrections in `platform/android.md §9` and `platform/ios.md §10a`, with the legend split "⚠️ API n+" vs "⚠️ differs". |
| D-16 | iOS manager creation | Lazy (first Bluetooth call) unless `BleRestoration.enable()` ran at startup. |
