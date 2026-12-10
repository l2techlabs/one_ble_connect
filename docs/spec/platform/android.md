# Android capability study

> Task T-101 · Phase 1 · Written 2026-12-10 · Clean room: built only from developer.android.com,
> source.android.com and the Bluetooth SIG. No other BLE library was opened.

This file maps every feature in PLAN.md §2 (central role, peripheral role, Android column of the
platform matrix) to the official Android API. It records API levels, permissions, documented limits,
and what our API must report through `capabilities` or throw as `BleNotSupported`.

**How to read the tags**

- `[S#]` points to a source in [§14 Sources](#14-sources). Every claim has one.
- *(design inference)* marks our own conclusion for the plugin design. It has no source because it
  is not a platform fact.
- **UNCONFIRMED** means no official page states it. It may still be true. It must be tested on a
  real device before we rely on it. All of these are collected in [§11](#11-claims-not-confirmed-from-an-official-page).
- "API N" means the API level where a class, method or constant was **added**. These come from the
  `data-version-added` / `data-version-deprecated` attributes of the official reference pages,
  read on 2026-12-10 (method in [§14](#14-sources)). The reference now lists levels up to **37**, plus minor levels
  **36.1**, **37.1** and **37.2**.

**Assumed baseline:** `minSdk 24`. This is an assumption to be fixed by the baseline ADR (T-008,
"minimum OS versions follow Flutter stable"). Every feature below whose API level is above 24 needs a
runtime `Build.VERSION.SDK_INT` check and a `capabilities` flag.

---

## 1. Version landmarks that matter to us

| API | Android | What changes for BLE |
|---|---|---|
| 21 | 5.0 | `BluetoothLeScanner`, `ScanFilter`, `ScanSettings`, `BluetoothLeAdvertiser` (legacy advertising), `requestMtu`, `requestConnectionPriority` [S3][S4][S10] |
| 23 | 6.0 | `connectGatt(..., transport)`, `TRANSPORT_LE`; scan callback types `FIRST_MATCH` / `MATCH_LOST`, match modes, `SCAN_MODE_OPPORTUNISTIC`; `BluetoothSocket.getMaxTransmitPacketSize` [S5][S7][S24] |
| 24 | 7.0 | Our assumed floor. Nothing BLE-specific documented for 24 itself. |
| 26 | 8.0 | Bluetooth 5 APIs: `isLe2MPhySupported`, `isLeCodedPhySupported`, `isLeExtendedAdvertisingSupported`, `isLePeriodicAdvertisingSupported`, `getLeMaximumAdvertisingDataLength`; `setPreferredPhy` / `readPhy`; `startAdvertisingSet` / `AdvertisingSet` / periodic advertising; `ScanSettings.setLegacy` / `setPhy`; `ScanResult.isLegacy` etc.; scan with `PendingIntent`; Companion Device Manager (`associate`) [S2][S3][S4][S7][S8][S11][S13][S17] |
| 29 | 10 | L2CAP CoC: `createL2capChannel`, `createInsecureL2capChannel`, `listenUsingL2capChannel`, `listenUsingInsecureL2capChannel`, `BluetoothServerSocket.getPsm`; apps targeting 29+ need `ACCESS_FINE_LOCATION` to get scan results; `ACCESS_BACKGROUND_LOCATION` added [S5][S2][S24][S25][S20] |
| 31 | 12 | New runtime permissions `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE`; `neverForLocation`; `BluetoothGattCallback.onServiceChanged`; FGS background-start restrictions; CDM `startObservingDevicePresence` + `CompanionDeviceService`; `BluetoothStatusCodes` [S19][S20][S6][S23][S14][S15][S21] |
| 33 | 13 | Memory-safe GATT overloads returning `int` status (`writeCharacteristic(c, value, type)`, `writeDescriptor(d, value)`, `notifyCharacteristicChanged(..., value)`), value-carrying callbacks; `ERROR_GATT_WRITE_REQUEST_BUSY`; `SCAN_FAILED_SCANNING_TOO_FREQUENTLY`; `enable()` deprecated (apps can no longer toggle Bluetooth); `getRemoteLeDevice(address, addressType)`; `POST_NOTIFICATIONS`; CDM `associate(request, executor, callback)` with `AssociationInfo` [S5][S6][S9][S21][S2][S12][S14][S20] |
| 34 | 14 | Stack requests ATT MTU 517 on the first `requestMtu` and ignores later requests; FGS type required (`connectedDevice` + `FOREGROUND_SERVICE_CONNECTED_DEVICE`); `CONNECTION_PRIORITY_DCK`; `AdvertisingSetParameters.setDiscoverable`; `CALLBACK_TYPE_ALL_MATCHES_AUTO_BATCH` [S16][S18][S20][S4][S11][S7] |
| 35 | 15 | `GATT_CONNECTION_TIMEOUT` (147); `getAddressType()`; `ADDRESS_TYPE_ANONYMOUS`; dataSync FGS 6 h / 24 h timeout (not connectedDevice) [S4][S5][S22] |
| 36 | 16 | `ACTION_KEY_MISSING` (bond loss), `ACTION_ENCRYPTION_CHANGE`; CDM `removeBond(int)`; new presence API (`ObservingDevicePresenceRequest`, `onDevicePresenceEvent`), old one deprecated; `BluetoothSocketSettings` [S5][S14][S15][S26] |
| 36.1 | 16 QPR | `requestSubrateMode` / `onSubrateChange`; `EXTRA_BOND_LOSS_REASON` [S4][S6][S5] |
| 37 | 17 | `connectGatt(Context, boolean, …)` overloads **deprecated** in favour of `connectGatt(BluetoothGattConnectionSettings, Executor, BluetoothGattCallback)`; `BluetoothDevice.connect()` / `disconnect()` / `cancelBondProcess()` / `createBond(int)` / `getBondStatus(int)`; `setPin` deprecated and needs `BLUETOOTH_PRIVILEGED` when targeting 37; `PHY_LE_HDT`; `isLeHighDataThroughputPhySupported` [S5][S2] |
| 37.2 | 17 QPR | `BluetoothGattCallback.onConnectionUpdated` / `BluetoothGattServerCallback.onConnectionUpdated` public [S6][S10] |

Minor levels (36.1, 37.2) cannot be detected by `SDK_INT` alone. Use `Build.VERSION.SDK_INT_FULL`
(added in API 36 per the reference's HTML attributes; not stated in the page text — UNCONFIRMED): "The major and minor SDK version of the software currently running on this
hardware device … Between these, Android may also release minor releases where SDK_INT remains
unchanged" [S53]. Guard it with `SDK_INT >= 36` before reading it, so an unconfirmed introduction level cannot crash older devices.

---

## 2. Permissions and manifest

### 2.1 Per target SDK × device SDK [S19][S20][S3]

"The set of permissions that you declare in your app depends on your app's target SDK version" [S19].
The reference pages also key on the target: "For apps targeting `Build.VERSION_CODES.R` or lower …
For apps targeting `Build.VERSION_CODES.S` or higher …" [S3][S4]. The **new** permissions only exist on
devices running 31+ [S20]. So the rule depends on **both** numbers:

| App target SDK | Device SDK | Scan | Connect / GATT | Advertise / GATT server | Location for scan results |
|---|---|---|---|---|---|
| any | ≤ 28 | `BLUETOOTH_ADMIN` (install-time) | `BLUETOOTH` | `BLUETOOTH_ADMIN` | `ACCESS_COARSE_LOCATION` suffices [S3] |
| ≤ 28 | 29–30 | same | same | same | `ACCESS_COARSE_LOCATION` suffices (FINE is required only when targeting 29+: "An App targeting Android Q or later must have `ACCESS_FINE_LOCATION`") [S3] |
| ≥ 29 | 29–30 | same | same | same | `ACCESS_FINE_LOCATION` [S3]; `ACCESS_BACKGROUND_LOCATION` to discover from a service / in background [S19] |
| ≤ 30 | ≥ 31 | legacy `BLUETOOTH`/`BLUETOOTH_ADMIN` + location, as for target ≤ 30 above [S3] ("For apps targeting R or lower, this requires … BLUETOOTH_ADMIN") | same | same | `ACCESS_FINE_LOCATION` (target 29–30) / `COARSE` (target ≤ 28) [S3] |
| ≥ 31 | ≥ 31 | `BLUETOOTH_SCAN` (runtime) | `BLUETOOTH_CONNECT` (runtime) | `BLUETOOTH_ADVERTISE` (runtime) | none with `usesPermissionFlags="neverForLocation"`, else `ACCESS_FINE_LOCATION` [S19][S3] |

**Plugin rule:** the Kotlin layer must read **both** `Build.VERSION.SDK_INT` and
`context.applicationInfo.targetSdkVersion` to pick the permission set to check and request. Row 4
(target ≤ 30 on a 31+ device) is the reason: `SDK_INT` alone would ask for permissions the app's
target does not use. **UNCONFIRMED:** the exact grant behaviour of row 4 (whether the system maps the
legacy permissions to "Nearby devices"); the reference only states which permission is required.

The three Android 12 permissions show one "Nearby devices" dialog [S19]. Location services: "Turning
off location services turns off Bluetooth scanning"; on Android 12 and higher, apps that declare
`neverForLocation` "can get Bluetooth scanning results even when location services are off" [S27].

### 2.2 Manifest our plugin should merge (draft)

```xml
<uses-feature android:name="android.hardware.bluetooth_le" android:required="false"/>
<uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30"/>
<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
                 android:usesPermissionFlags="neverForLocation"/>
<uses-permission android:name="android.permission.BLUETOOTH_CONNECT"/>
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30"/>
```

Source of each line: [S19]. This is the **central-only default**.

**Proposed for G1 — minimum app target SDK 31.** The `maxSdkVersion="30"` caps above are device
levels, so this manifest does not grant the legacy permissions that row 4 of §2.1 (target ≤ 30 on a
31+ device) needs. Proposal: the plugin supports apps targeting API 31 or higher only, and
`prepare()` reports a clear configuration error otherwise *(design inference)*. New Flutter 3.44
apps target a level well above 31 (`flutter.targetSdkVersion`; UNCONFIRMED exact value). Alternative if rejected: document that such apps must lift the caps
with `tools:remove="android:maxSdkVersion"`.

Opt-in, declared by the app itself
(not merged by the plugin):

- Peripheral role: `<uses-permission android:name="android.permission.BLUETOOTH_ADVERTISE"/>` [S19].
- Background: FGS / CDM permissions from §2.3.

Design points:

- **`neverForLocation` filters some beacons:** "If you include `neverForLocation` … some BLE beacons
  are filtered from the scan results" [S19]. Beacon parsers in our helpers will not see them. The
  plugin cannot decide this for the app. → open question Q1.
- **Apps that need location on 31+ must override the plugin's manifest.** The plugin manifest is a
  library manifest, so the app's main manifest wins only through merge markers [S54]:
  - drop the flag: `<uses-permission android:name="android.permission.BLUETOOTH_SCAN"
    tools:remove="android:usesPermissionFlags"/>`;
  - lift the cap: `<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION"
    tools:remove="android:maxSdkVersion"/>` (or `tools:replace` with a new value).
  The README/cookbook must show this; the plugin then requests `ACCESS_FINE_LOCATION` at runtime on
  31+ when the merged manifest declares it without a cap. **UNCONFIRMED:** that `tools:remove` on
  `android:usesPermissionFlags` behaves as documented for generic attributes (verify on a build).
- Keeping advertise and background permissions opt-in means central-only apps show no extra
  permission rows. **UNCONFIRMED** whether Play policy cares; this is a hygiene choice.
- `<uses-feature … required="false">` plus `PackageManager.hasSystemFeature(FEATURE_BLUETOOTH_LE)` at
  runtime → `capabilities.bleSupported` [S19].

### 2.3 Extra permissions per feature

| Feature | Extra permission | API | Source |
|---|---|---|---|
| Background scan from a service on 29–30 | `ACCESS_BACKGROUND_LOCATION` | 29 | [S19][S20] |
| Foreground service (any) | `FOREGROUND_SERVICE` (normal) | 28 | [S20] |
| FGS type `connectedDevice` | `FOREGROUND_SERVICE_CONNECTED_DEVICE` + manifest `foregroundServiceType="connectedDevice"` | 34 | [S18][S20] |
| FGS notification visible in drawer | `POST_NOTIFICATIONS` (runtime). Not required to *start* an FGS | 33 | [S28] |
| CDM | `<uses-feature android:name="android.software.companion_device_setup"/>` | 26 | [S13] |
| CDM run/start FGS in background | `REQUEST_COMPANION_RUN_IN_BACKGROUND` (26), `REQUEST_COMPANION_USE_DATA_IN_BACKGROUND` (26), `REQUEST_COMPANION_START_FOREGROUND_SERVICES_FROM_BACKGROUND` (31) | — | [S20][S29] |
| CDM presence observation | `REQUEST_OBSERVE_COMPANION_DEVICE_PRESENCE` | 31 | [S20][S14] |
| `setPairingConfirmation`, `requestSubrateMode`, directed / custom-address advertising, scan by RPA/IRK filter, batch-abbreviated scans | `BLUETOOTH_PRIVILEGED` (system apps only) | — | [S5][S4][S8][S3] |

`BLUETOOTH_PRIVILEGED` is not available to normal apps, so every feature behind it is **not
supported** for us (see §10).

---

## 3. Central role

### 3.1 Adapter state and capabilities

| Item | API | Min API | Notes |
|---|---|---|---|
| Get adapter | `BluetoothManager.getAdapter()` | 18 | `BluetoothAdapter.getDefaultAdapter()` deprecated 31 [S2][S30] |
| BLE present | `PackageManager.hasSystemFeature(FEATURE_BLUETOOTH_LE)` | — | [S19] |
| State | `BluetoothAdapter.getState()`, `STATE_OFF/TURNING_ON/ON/TURNING_OFF` (10–13), broadcast `ACTION_STATE_CHANGED` with `EXTRA_STATE`, `EXTRA_PREVIOUS_STATE` | 5 | [S2] |
| Ask user to enable | `ACTION_REQUEST_ENABLE` activity (needs `BLUETOOTH_CONNECT` on 31+) | 5 | [S2] |
| Enable/disable programmatically | `enable()` / `disable()` | 5, **deprecated 33** | Targeting 33+: "will always fail and return false" [S2] → `BleNotSupported` on 33+, and we should not offer it at all (see Q2). |
| Scanner / advertiser objects | `getBluetoothLeScanner()` (null if BT off), `getBluetoothLeAdvertiser()` (null if off **or not supported**) | 21 | [S2][S36] |
| Feature checks | `isLe2MPhySupported`, `isLeCodedPhySupported`, `isLeExtendedAdvertisingSupported`, `isLePeriodicAdvertisingSupported`, `getLeMaximumAdvertisingDataLength` | 26 | [S2] |
| Feature checks | `isMultipleAdvertisementSupported`, `isOffloadedFilteringSupported`, `isOffloadedScanBatchingSupported` | 21 | [S2] |
| Feature check | `isLeHighDataThroughputPhySupported` | 37 | [S2] (out of 1.0 scope; record only) |

**Capabilities to expose:** `bleSupported`, `adapterState`, `canRequestEnable` (true), `canToggleAdapter`
(false on 33+), `le2MPhy`, `leCodedPhy`, `extendedAdvertising`, `periodicAdvertising`,
`maxAdvertisingDataLength`, `multipleAdvertisement`, `offloadedFiltering`, `offloadedBatching`.
The feature flags are hardware facts, valid only while the adapter is on; re-read them on every
`STATE_ON`. **UNCONFIRMED:** whether `isLe*Supported` returns valid values while the adapter is off.

### 3.2 Permission check and request

Plain `ContextCompat.checkSelfPermission` / `Activity.requestPermissions` with the set from §2.1 chosen
by `SDK_INT` [S19]. The plugin needs an `Activity` (Flutter `ActivityAware`) to request. Our
`prepare()` must return a per-permission result (scan / connect / advertise / location /
notifications), because the user can grant a subset.

### 3.3 Scanning

| Item | API | Min API | Source |
|---|---|---|---|
| Start/stop with callback | `BluetoothLeScanner.startScan(List<ScanFilter>, ScanSettings, ScanCallback)`, `stopScan(ScanCallback)` | 21 | [S3] |
| Results | `ScanCallback.onScanResult(callbackType, ScanResult)`, `onBatchScanResults(List)`, `onScanFailed(int)` | 21 | [S9] |
| Filter: service UUID (+ mask) | `ScanFilter.Builder.setServiceUuid(uuid[, mask])` | 21 | [S32] |
| Filter: name | `setDeviceName(String)` (exact match) | 21 | [S32] |
| Filter: manufacturer data (+ mask) | `setManufacturerData(id, data[, mask])` | 21 | [S32] |
| Filter: service data (+ mask) | `setServiceData(uuid, data[, mask])` | 21 | [S32] |
| Filter: address | `setDeviceAddress(String)` — address type defaults to PUBLIC; filtering by random address or IRK needs `BLUETOOTH_PRIVILEGED` | 21 | [S32][S3] |
| Filter: solicitation UUID | `setServiceSolicitationUuid` | 29 | [S32] |
| Filter: any AD type | `setAdvertisingDataType`, `setAdvertisingDataTypeWithData` | 33 | [S32] |
| Scan mode | `SCAN_MODE_LOW_POWER` (0, default), `BALANCED` (1), `LOW_LATENCY` (2) (21); `OPPORTUNISTIC` (−1) (23) | 21/23 | [S7] |
| Callback type | `CALLBACK_TYPE_ALL_MATCHES` (21), `FIRST_MATCH` / `MATCH_LOST` (23), `ALL_MATCHES_AUTO_BATCH` (34, report delay ≥ 600 000 ms) | 21–34 | [S7] |
| Match mode / count | `setMatchMode`, `setNumOfMatches` | 23 | [S11b] |
| Batching | `setReportDelay(ms)`: >0 delivers after max(delay, 5000 ms); `flushPendingScanResults` | 21 | [S11b][S3] |
| Extended advertising | `ScanSettings.Builder.setLegacy(false)` — default is `true` ("only legacy advertisements") | 26 | [S11b] |
| Scan PHY | `setPhy(PHY_LE_1M \| PHY_LE_CODED \| PHY_LE_ALL_SUPPORTED)`, "used only if setLegacy is set to false"; unsupported PHY → scan fails | 26 | [S11b][S7] |
| Extended result fields | `ScanResult.isLegacy`, `isConnectable`, `getPrimaryPhy`, `getSecondaryPhy`, `getAdvertisingSid`, `getTxPower`, `getPeriodicAdvertisingInterval`, `getDataStatus` (`DATA_COMPLETE` / `DATA_TRUNCATED`) | 26 | [S33] |
| Common result fields | `getDevice`, `getRssi`, `getScanRecord` (raw bytes + parsed), `getTimestampNanos` | 21 | [S33] |

**Documented limits and quirks**

- **Unfiltered scans stop when the screen is off** and resume when it turns on. "To avoid this, do
  filtered scanning" [S3]. Our API must document this and should warn (log) on unfiltered scans.
- **Background apps get low-power scans:** `SCAN_MODE_LOW_POWER` "is enforced if the scanning
  application is not in foreground"; `LOW_LATENCY` is recommended only in foreground [S7].
- **Scan failures:** `SCAN_FAILED_ALREADY_STARTED` (1), `APPLICATION_REGISTRATION_FAILED` (2),
  `INTERNAL_ERROR` (3), `FEATURE_UNSUPPORTED` (4) (API 21); `OUT_OF_HARDWARE_RESOURCES` (5) and
  `SCANNING_TOO_FREQUENTLY` (6) (API 33) [S9]. "Fails to start scan as application tries to scan too
  frequently" is the only official statement of scan throttling [S9].
- **Throttle numbers: UNCONFIRMED.** No official page states the start/stop limit per time window
  (commonly cited as 5 starts per 30 s, from Android 7.0), nor that throttled scans before API 33 fail
  *silently* with no callback. Searched: Android 7.0 changes/overview, find-ble-devices, source.android.com
  BLE page [S34][S35][S36][S27]. Our scan-throttle guard (PLAN §2) must therefore be **configurable**,
  with a conservative default, and must map `SCANNING_TOO_FREQUENTLY` to a typed error. Measure the
  real limit on devices in Phase 4.
- **Long-running scan downgrade: UNCONFIRMED.** No official page states that scans running for
  ~30 minutes are downgraded to opportunistic.
- Battery guidance: "Never scan on a loop, and always set a time limit on your scan" [S36].
- BLE and classic discovery cannot run at the same time [S36].
- `getBluetoothLeScanner()` returns null when Bluetooth is off [S36][S2] → typed `BlePoweredOff`.
- Hardware filter offload exists since Android 6 and also works for batch scans [S27];
  `isOffloadedFilteringSupported()` tells whether this device has it [S2].

### 3.4 Background scanning (`PendingIntent`)

| Item | API | Min API | Source |
|---|---|---|---|
| Start | `startScan(List<ScanFilter>, ScanSettings, PendingIntent)` → `int` (0 = success, else a `SCAN_FAILED_*` code) | 26 | [S3] |
| Stop | `stopScan(PendingIntent)` — "do not use the FLAG_CANCEL_CURRENT flag. Otherwise, the stop scan may have no effect." | 26 | [S3] |
| Delivered extras | `EXTRA_LIST_SCAN_RESULT`, `EXTRA_ERROR_CODE`, `EXTRA_CALLBACK_TYPE` | 26 | [S3] |

"Use this method of scanning if your process is not always running and it should be started when scan
results are available" [S3]. The BLE background guide recommends it for finding devices; for the work
that follows it recommends a Worker/Job ("can only support short duration communication"), and notes
that below Android 12 you can start a foreground service directly from the `PendingIntent` [S29].
Same permissions as a normal scan; on 29–30 add `ACCESS_BACKGROUND_LOCATION` [S19].

**Design impact** *(design inference)*: results arrive in a `BroadcastReceiver`, possibly in a fresh process with **no
Flutter engine running**. Our API needs a headless-entry design (a registered top-level Dart callback,
or persist-and-deliver-on-next-launch). → Q5. "Scheduling periodic scans to find devices is
discouraged" [S29].

### 3.5 Connections

| Item | API | Min API | Source |
|---|---|---|---|
| Connect | `BluetoothDevice.connectGatt(Context, autoConnect, callback, TRANSPORT_LE)` | 23 (dep 37) | [S5] |
| Connect with PHY / Handler | `connectGatt(..., transport, phyMask[, Handler])` — PHY "does not take effect if autoConnect is set to true" | 26 (dep 37) | [S5] |
| Connect (new) | `connectGatt(BluetoothGattConnectionSettings, Executor, BluetoothGattCallback)` | 37 | [S5] |
| Device from address | `BluetoothAdapter.getRemoteDevice(String)` (5); `getRemoteLeDevice(address, addressType)` (33) — "always returned for a valid hardware address and type, even if this adapter has never seen that device" | 5/33 | [S2] |
| Address type | `BluetoothDevice.getAddressType()` | 35 | [S5] |
| Disconnect | `BluetoothGatt.disconnect()` — "Disconnects an established connection, or cancels a connection attempt currently in progress" | 18 | [S4] |
| Release | `BluetoothGatt.close()` — "call this method as early as possible after it is done with this GATT client" | 18 | [S4][S37] |
| Reconnect same object | `BluetoothGatt.connect()` | 18 | [S4] |
| State callback | `onConnectionStateChange(gatt, status, newState)` | 18 | [S6] |
| Connected devices | `BluetoothManager.getConnectedDevices(GATT)`; `getConnectionState(device, GATT)` | 18 | [S30] |
| Link layer events | `ACTION_ACL_CONNECTED` / `ACTION_ACL_DISCONNECTED` (with `EXTRA_TRANSPORT` from 33) | 5 | [S5] |
| Connection timeout status | `GATT_CONNECTION_TIMEOUT` (147, 0x93) | 35 | [S4] |

- **autoConnect:** "Whether to directly connect to the remote device (false) or to automatically
  connect as soon as the remote device becomes available (true)" [S5]. The background guide spells
  out the two modes [S29]:
  - Direct connect (`false`): "Try to connect to the peripheral device directly, and fail if the
    device isn't available. In case of disconnection, the GATT client doesn't automatically try to
    reconnect."
  - Auto connect (`true`): "In case of a disconnection initiated by the peripheral or because the
    peripheral is out of range, the GATT client automatically tries to reconnect when the peripheral
    is available."
- **Connection requests are queued by the OS:** "Android 9 (API level 28) and lower allow only one
  connection request at a time and queue all subsequent requests. In Android 10 and higher, the
  system groups connection requests for batched execution" [S29]. Consequence for us: on ≤ 28 a
  pending connect to an absent device blocks later connects, and time spent waiting in the OS queue
  counts against our `ConnectOptions.timeout` (→ Q6). Our core must apply its own timeout and cancel
  with `disconnect()` + `close()`. **UNCONFIRMED:** the actual timing numbers (OS-side direct-connect
  timeout, autoConnect latency).
- Connections from the background are allowed, "although the connection is closed if your process
  is killed" [S29].
- **Timeouts are ours:** no official connect timeout setting exists in the pre-37 API.
  **UNCONFIRMED:** whether `BluetoothGattConnectionSettings` (37) adds one — not read for this study.
- **Many devices at once:** one `BluetoothGatt` per device. **UNCONFIRMED:** no official page states a
  maximum number of simultaneous LE connections; it is controller-dependent. `capabilities` cannot
  report it; document it.
- **Auto-reconnect:** Android has two native mechanisms: `autoConnect=true` and `BluetoothGatt.connect()`
  on an existing object [S5][S4]. Our reconnect-with-backoff policy lives in the Dart core (PLAN §3) and
  can use either. → Q6.
- **Status 133 / `GATT_ERROR`: UNCONFIRMED.** Status 133 (0x85) is **not** a documented constant on
  `BluetoothGatt` or in `BluetoothGattCallback` [S4][S6]. Documented statuses: `GATT_SUCCESS` 0,
  `READ_NOT_PERMITTED` 2, `WRITE_NOT_PERMITTED` 3, `INSUFFICIENT_AUTHENTICATION` 5,
  `REQUEST_NOT_SUPPORTED` 6, `INVALID_OFFSET` 7, `INSUFFICIENT_AUTHORIZATION` 8 (33),
  `INVALID_ATTRIBUTE_LENGTH` 13, `INSUFFICIENT_ENCRYPTION` 15, `CONNECTION_CONGESTED` 143 (21),
  `CONNECTION_TIMEOUT` 147 (35), `FAILURE` 257 [S4]. Our error mapping must keep **unknown status
  codes as raw integers** (`BleGattError.status`) rather than collapsing them, so 133 and
  vendor codes stay visible.

### 3.6 Connection priority, PHY, RSSI, MTU, subrating

| Item | API | Min API | Source |
|---|---|---|---|
| Connection priority | `requestConnectionPriority(BALANCED 0 \| HIGH 1 \| LOW_POWER 2)` (21), `DCK 3` (34). Returns `false` if the client is not registered. | 21 | [S4] |
| Connection params callback | `onConnectionUpdated(gatt, interval, latency, timeout, status)` — interval in 1.25 ms units (6–3200), latency 0–499, timeout in 10 ms units (10–3200) | **37.2** | [S6] |
| PHY set / read | `setPreferredPhy(tx, rx, options)` → `onPhyUpdate` "even if no PHY change happens"; `readPhy()` → `onPhyRead`; `PHY_LE_1M/2M/CODED`, `PHY_OPTION_NO_PREFERRED/S2/S8` | 26 | [S4][S6][S5] |
| RSSI | `readRemoteRssi()` → `onReadRemoteRssi` | 18 | [S4][S6] |
| MTU | `requestMtu(int)` → `onMtuChanged(gatt, mtu, status)`; the callback also fires "in response to a connection event" | 21 | [S4][S6] |
| Subrating | `requestSubrateMode(int)` — needs `BLUETOOTH_PRIVILEGED` or a CDM association | 36.1 | [S4] |

- **Connection priority** intervals in ms are **not documented** for any constant [S4]. HIGH is for
  "large amounts of data … Once the transfer is complete, the application should request …
  BALANCED" [S4]. The reference announces that, for apps targeting a future release ("Android D";
  level not yet assigned — `CINNAMON_BUN` = 37 and `BAKLAVA` = 36 already exist [S55]), a device
  with a CDM association will only accept priority requests from the associated app [S4]. This does
  not apply to any released level today.
- **MTU on Android 14+:** "the Android Bluetooth stack requests the BLE ATT MTU to 517 bytes when the
  first GATT client requests an MTU … and disregards all subsequent MTU requests on that ACL
  connection." The final value is `min(517, remoteMtu)`. Payload per write = MTU − headers
  ("reduce 5 bytes … for the headers" in their example; for ATT Write the header is 3 bytes [S38]) [S16][S4].
  So `requestMtu(n)` on 34+ does **not** guarantee `n`; always use the value from `onMtuChanged`.
- **MTU range:** max ATT MTU 517 per [S16]. Min 23 is the LE default ATT_MTU from the Core spec
  [S38]. **UNCONFIRMED** on an Android page: what `requestMtu` does for values < 23 or > 517.
- "When performing a write request operation (write without response), the data sent is truncated to
  the MTU size" [S4] → `writeLarge` chunking must use `mtu − 3`.
- **Capabilities:** `canRequestMtu` (true), `canRequestConnectionPriority` (true), `canSetPhy`
  (`SDK_INT >= 26` && 2M/Coded supported), `canReadConnectionParameters` (37.2+ only).

### 3.7 GATT client

| Item | API | Min API | Source |
|---|---|---|---|
| Discover | `discoverServices()` → `onServicesDiscovered`; `getServices()` (empty if not discovered), `getService(uuid)` | 18 | [S4][S6] |
| Included services | `BluetoothGattService.getIncludedServices()` | 18 | [S39] |
| Characteristic properties | `PROPERTY_READ/WRITE/WRITE_NO_RESPONSE/NOTIFY/INDICATE/SIGNED_WRITE/EXTENDED_PROPS/BROADCAST` | 18 | [S40] |
| Read | `readCharacteristic(c)` → `onCharacteristicRead(gatt, c, value, status)` (33) / deprecated 3-arg (18) | 18 | [S4][S6] |
| Write | `writeCharacteristic(c, value, writeType) → int` (33); `writeCharacteristic(c) → boolean` (18, **deprecated 33**, "not memory safe"); `WRITE_TYPE_DEFAULT/NO_RESPONSE/SIGNED` | 18/33 | [S4][S40] |
| Write result | `onCharacteristicWrite(gatt, c, status)` | 18 | [S6] |
| Descriptors | `readDescriptor`, `writeDescriptor(d, value) → int` (33) / `writeDescriptor(d)` (18, dep 33); `onDescriptorRead(…, status, value)` (33) | 18/33 | [S4][S6] |
| Notify / indicate | `setCharacteristicNotification(c, true)` **plus** write CCCD (`ENABLE_NOTIFICATION_VALUE` / `ENABLE_INDICATION_VALUE`) | 18 | [S4][S41] |
| Value updates | `onCharacteristicChanged(gatt, c, value)` (33) / 2-arg (18, dep 33) | 18/33 | [S6] |
| Reliable write | `beginReliableWrite()`, `executeReliableWrite()` → `onReliableWriteCompleted`, `abortReliableWrite()` (19) | 18 | [S4][S6] |
| Services changed | `onServiceChanged(gatt)` — "GATT database is out of sync … discoverServices should be called to re-discover" | **31** | [S6] |

- **Notifications need two steps.** `setCharacteristicNotification` only enables local delivery; the
  official sample then writes the Client Characteristic Configuration descriptor [S41]. The CCCD UUID
  0x2902 is a SIG assigned number [S42]; the Android page refers to it only by a sample constant.
- **One operation at a time: partly confirmed.** No official page says "one outstanding GATT
  operation per connection" in those words [S4]. What *is* documented: the 33+ write overloads return
  `ERROR_GATT_WRITE_REQUEST_BUSY` (201) "issued to a busy remote device" [S21][S4]; the older calls
  return `false` when they cannot start [S4]. Our per-device queue (PLAN §2 reliability layer) must
  serialize every GATT call (read, write, descriptor, MTU, PHY, RSSI, priority, discover) and wait for
  the matching callback before the next. **UNCONFIRMED:** that write-without-response also needs
  serializing; treat a `BUSY`/`false` result as retryable with backoff.
- **Flow control for write-without-response:** `GATT_CONNECTION_CONGESTED` (143) exists [S4].
  **UNCONFIRMED:** exact semantics of when the stack reports congestion for no-response writes, and
  whether `onCharacteristicWrite` fires for `WRITE_TYPE_NO_RESPONSE` as a flow-control signal. Must be
  measured in Phase 4 before `writeLarge` relies on it.
- **Long reads/writes: UNCONFIRMED.** No official page states that `readCharacteristic` uses Read Blob
  for values longer than MTU−1, or that `WRITE_TYPE_DEFAULT` with a value longer than MTU−3 becomes a
  Prepare/Execute long write. The ATT procedures exist in the Core spec [S38]. Max attribute value is
  512 bytes (`notifyCharacteristicChanged` throws above 512 [S10]; `GATT_MAX_ATTR_LEN(517)` naming in
  [S16]). Test on a device.
- **Reliable write:** documented. Each queued write gets `onCharacteristicWrite`, and the app "is
  responsible for verifying if the value has been transmitted accurately" before `executeReliableWrite`
  [S4]. The javadoc still names the deprecated `writeCharacteristic(c)` for queuing.
  **UNCONFIRMED:** that the 33+ `writeCharacteristic(c, value, type)` overload participates in reliable
  write the same way (the same paragraph mentions it for the callback). Test.
- **Services changed / refresh:** `onServiceChanged` exists from 31 only. Below 31 there is **no
  public callback**. There is **no public method to clear the GATT cache** ("refresh" is not in the
  public `BluetoothGatt` method list [S4]). So: on 31+ re-discover on `onServiceChanged`; below 31,
  the app can only re-discover manually (or reconnect). `capabilities.servicesChangedEvent =
  SDK_INT >= 31`. A `clearGattCache()` API must not exist (no public native call).
- **Value copies:** the deprecated APIs read values from mutable characteristic objects ("not memory
  safe") [S4]. On 33+ use the value-carrying overloads; below 33 copy the value inside the callback.

### 3.8 Bonding and pairing; bonded and system devices

| Item | API | Min API | Source |
|---|---|---|---|
| Create bond | `BluetoothDevice.createBond()` → `false` "on immediate error"; result via `ACTION_BOND_STATE_CHANGED` (`EXTRA_BOND_STATE`, `EXTRA_PREVIOUS_BOND_STATE`). "Android system services will handle the necessary user interactions" | 19 | [S5] |
| Bond state | `getBondState()`: `BOND_NONE 10`, `BOND_BONDING 11`, `BOND_BONDED 12`; `getBondStatus(int transport)` | 5 / 37 | [S5] |
| Cancel bonding | `cancelBondProcess()` | 37 | [S5] |
| Remove bond | No public `BluetoothDevice.removeBond` [S5]. `CompanionDeviceManager.removeBond(associationId)` for CDM-associated devices | 36 | [S14] |
| Pairing request | `ACTION_PAIRING_REQUEST` (19) with `EXTRA_PAIRING_VARIANT`, `EXTRA_PAIRING_KEY` | 19 | [S5] |
| Answer pairing | `setPairingConfirmation(boolean)` needs `BLUETOOTH_PRIVILEGED`; `setPin(byte[])` deprecated 37 and needs `BLUETOOTH_PRIVILEGED` when targeting 37 | 19 | [S5] |
| Bond loss | `ACTION_KEY_MISSING` (36): the system disconnects the ACL but keeps the bond; `EXTRA_BOND_LOSS_REASON` (36.1) | 36 | [S5][S26] |
| Encryption change | `ACTION_ENCRYPTION_CHANGE` | 36 | [S5] |
| Bonded devices | `BluetoothAdapter.getBondedDevices()` — empty set if not `STATE_ON` | 5 | [S2] |
| System-connected devices | `BluetoothManager.getConnectedDevices(BluetoothProfile.GATT)` | 18 | [S30] |
| Device type | `getType()` → `DEVICE_TYPE_LE` etc. | 18 | [S5] |

- Pairing UI is OS-driven; normal apps cannot supply PIN/confirm programmatically (privileged) [S5].
  Our `bond()` = `createBond()` + await bond-state broadcast. Pairing can also start implicitly when a
  characteristic needs encryption (`GATT_INSUFFICIENT_AUTHENTICATION`/`ENCRYPTION`) [S4] —
  **UNCONFIRMED** on an official page that Android triggers pairing automatically in that case.
- `removeBond`: `BleNotSupported` unless the device is CDM-associated and `SDK_INT >= 36`.
  `capabilities.canRemoveBond`.
- Bond-loss event: available only on 36+. `capabilities.bondLossEvent`.

### 3.9 L2CAP channels (central side)

| Item | API | Min API | Source |
|---|---|---|---|
| Open | `BluetoothDevice.createL2capChannel(psm)` (secure: authenticated + encrypted), `createInsecureL2capChannel(psm)`; then `BluetoothSocket.connect()` | 29 | [S5] |
| Stream | `BluetoothSocket.getInputStream/getOutputStream`, `getMaxTransmitPacketSize`, `getMaxReceivePacketSize` (23), `getConnectionType()` → `TYPE_LE` (36) | 29 | [S24] |
| Socket settings | `BluetoothDevice.createUsingSocketSettings(BluetoothSocketSettings)` | 36 | [S5] |

"The supported Bluetooth transport is LE only." "Application using this API is responsible for
obtaining PSM value from remote device" [S5]. `connect()` is blocking Java I/O → must run off the main
thread. `capabilities.l2cap = SDK_INT >= 29`; below → `BleNotSupported`.

### 3.10 Background operation and "state restoration"

Android has no iOS-style state restoration. The official building blocks [S29]:

1. **Process alive + foreground service** of type `connectedDevice` (type constant 29; mandatory type
   declaration from 34, with `FOREGROUND_SERVICE_CONNECTED_DEVICE`) [S18][S20][S43]. Runtime
   prerequisite: at least one of `BLUETOOTH_CONNECT`/`ADVERTISE`/`SCAN` granted (or others listed)
   [S18]. Starting an FGS **from the background** is blocked for apps targeting 31+
   (`ForegroundServiceStartNotAllowedException`), except listed exemptions, including CDM apps holding
   `REQUEST_COMPANION_START_FOREGROUND_SERVICES_FROM_BACKGROUND` or
   `REQUEST_COMPANION_RUN_IN_BACKGROUND` [S44].
2. **CompanionDeviceService presence** (31+): the system binds the service when an associated device
   appears; "The app doesn't need to remain running" [S14][S15]. For devices with rotating addresses:
   bond them (RPA) [S14][S29]. Recommended by the guide for long-lived background use [S29].
3. **`PendingIntent` scan** (26+) to wake the app on a match (§3.4) [S3][S29].
4. Worker/Job for short follow-up work [S29].

Notes:
- `POST_NOTIFICATIONS` (33): not needed to start an FGS; if denied, the FGS notice shows only in the
  Task Manager, not the drawer [S28].
- Android 15: the 6 h / 24 h limit applies to `dataSync` and `mediaProcessing`, **not**
  `connectedDevice`; `BOOT_COMPLETED` may not launch `dataSync` etc. but `connectedDevice` is not on
  that list [S22]. → use `connectedDevice`, never `dataSync`, for BLE.
- Android 14: the system checks FGS-type prerequisites when the service starts; failure throws
  `SecurityException` (stated for the general case; **UNCONFIRMED** wording specifically for
  `connectedDevice`) [S44].

**Design impact** *(design inference)*: "background mode" on Android means the app (not the plugin) owns a
`connectedDevice` FGS, or the plugin ships an optional one. Either way it needs a notification and
an Activity-less engine path. → Q5, Q7.

### 3.11 Accessory pairing UI — Companion Device Manager

| Item | API | Min API | Source |
|---|---|---|---|
| Request | `AssociationRequest.Builder().addDeviceFilter(BluetoothLeDeviceFilter).setSingleDevice(bool)` | 26 | [S12][S13] |
| LE filter | `BluetoothLeDeviceFilter.Builder.setNamePattern`, `setScanFilter(ScanFilter)`, `setRawDataFilter` | 26 | [S45] |
| Associate (old) | `associate(request, Callback, Handler)`; `Callback.onDeviceFound(IntentSender)` (26, dep 33); result Intent `EXTRA_DEVICE` (dep 33) — "for Bluetooth LE - ScanResult" | 26 | [S14][S46] |
| Associate (new) | `associate(request, Executor, Callback)`; `onAssociationPending(IntentSender)`, `onAssociationCreated(AssociationInfo)`, `onFailure(CharSequence)`; result `EXTRA_ASSOCIATION` | 33 | [S14][S46] |
| Result device | `AssociationInfo.getDeviceMacAddress()` (33), `getAssociatedDevice()` (34) | 33/34 | [S47] |
| Manage | `getMyAssociations()` (33; `getAssociations()` dep 33), `disassociate(int)` (33) | 26/33 | [S14] |
| Profiles | `setDeviceProfile(String)` | 31 | [S12] |
| Presence | `startObservingDevicePresence(String)` (31, dep 36) → `CompanionDeviceService.onDeviceAppeared/Disappeared`; `startObservingDevicePresence(ObservingDevicePresenceRequest)` + `onDevicePresenceEvent` (36) | 31/36 | [S14][S15] |

- The chooser is launched by the app with the `IntentSender` (needs an Activity) [S13].
- CDM scanning does **not** need location permission on 26+, but "requires Location Services to be
  enabled" [S13]. **Contradiction in the guide:** prose says BLE selection returns a `ScanResult`
  (matches the `EXTRA_DEVICE` reference), sample code casts to `BluetoothDevice` [S13][S14]. Handle both.
- An association also unlocks: connection-priority control for apps targeting a future release
  ("Android D"; level not yet assigned) [S4], `requestSubrateMode` [S4],
  `setAlias` [S5], FGS-from-background exemption [S44], `removeBond` (36) [S14].

---

## 4. Peripheral role

### 4.1 GATT server

| Item | API | Min API | Source |
|---|---|---|---|
| Open | `BluetoothManager.openGattServer(Context, BluetoothGattServerCallback)` (only public overload) | 18 | [S30] |
| Services | `addService(service)` → `onServiceAdded(status, service)`. "Do not add another service before this callback." `removeService`, `clearServices`, `getServices` | 18 | [S10][S48] |
| Included / secondary services | `BluetoothGattService(uuid, SERVICE_TYPE_PRIMARY \| SECONDARY)`, `addService(included)` | 18 | [S39] |
| Characteristic permissions | `PERMISSION_READ/WRITE[_ENCRYPTED[_MITM]]`, `PERMISSION_WRITE_SIGNED[_MITM]` | 18 | [S40] |
| Read / write requests | `onCharacteristicReadRequest`, `onCharacteristicWriteRequest(device, id, c, preparedWrite, responseNeeded, offset, value)`, same for descriptors; app "must call sendResponse" | 18 | [S48] |
| Long / reliable write (server side) | `preparedWrite=true` → queue; `onExecuteWrite(device, id, execute)` commits or cancels | 18 | [S48] |
| Respond | `sendResponse(device, requestId, status, offset, value)` | 18 | [S10] |
| Notify / indicate | `notifyCharacteristicChanged(device, c, confirm, value) → int` (33); boolean 3-arg (18, dep 33); value > 512 bytes → `IllegalArgumentException` | 18/33 | [S10] |
| Flow control | `onNotificationSent(device, status)` — "an application must wait for this callback to be received before sending additional notifications" | 21 | [S48] |
| Subscribers | No dedicated API: track CCCD writes in `onDescriptorWriteRequest` per device + `onConnectionStateChange` | 18 | [S48] (inference) |
| MTU (server) | `onMtuChanged(device, mtu)` | 22 | [S48] |
| PHY (server) | `setPreferredPhy(device, …)`, `readPhy(device)`, `onPhyUpdate/onPhyRead` | 26 | [S10][S48] |
| Connection events | `onConnectionStateChange(device, status, newState)`; `connect(device, autoConnect)`, `cancelConnection(device)` | 18 | [S10][S48] |
| Connection params (server) | `onConnectionUpdated` | 37.2 | [S48] |

Permissions: `BLUETOOTH_CONNECT` on 31+ for all server calls [S10]. `getConnectedDevices`,
`getConnectionState` on `BluetoothGattServer` throw `UnsupportedOperationException`; use
`BluetoothManager.getConnectedDevices(GATT_SERVER)` [S10][S30].

Design *(design inference)*: one server instance per app process; service registration is serial (queue `addService`);
notifications per device are serial (wait for `onNotificationSent`). Subscriber tracking is ours.
**UNCONFIRMED:** whether the stack itself persists CCCD state for bonded clients across reconnects.

### 4.2 Advertising

| Item | API | Min API | Source |
|---|---|---|---|
| Legacy start/stop | `BluetoothLeAdvertiser.startAdvertising(settings, data[, scanResponse], AdvertiseCallback)`, `stopAdvertising(callback)` — "up to 31 bytes" | 21 | [S8] |
| Advertise data | `AdvertiseData.Builder`: `addServiceUuid`, `addServiceData`, `addManufacturerData`, `setIncludeDeviceName`, `setIncludeTxPowerLevel` (21); `addServiceSolicitationUuid` (31); `addTransportDiscoveryData` (33) | 21 | [S49] |
| Legacy errors | `ADVERTISE_FAILED_DATA_TOO_LARGE 1`, `TOO_MANY_ADVERTISERS 2`, `ALREADY_STARTED 3`, `INTERNAL_ERROR 4`, `FEATURE_UNSUPPORTED 5` | 21 | [S50] |
| Advertising sets | `startAdvertisingSet(params, data, scanResponse, periodicParams, periodicData[, duration, maxExtendedAdvertisingEvents], AdvertisingSetCallback[, Handler])`, `stopAdvertisingSet(callback)` | 26 | [S8] |
| Set parameters | `AdvertisingSetParameters.Builder`: `setLegacyMode`, `setConnectable`, `setScannable`, `setPrimaryPhy` (1M/Coded), `setSecondaryPhy` (1M/2M/Coded), `setInterval` (0.625 ms units, ≥160), `setTxPowerLevel` (−127…20 dBm), `setIncludeTxPower`, `setAnonymous` (26); `setDiscoverable` (34) | 26/34 | [S11][S51] |
| Live updates | `AdvertisingSet.setAdvertisingData`, `setScanResponseData`, `setAdvertisingParameters` (only when not active), `enableAdvertising(enable, duration, maxEvents)` | 26 | [S17] |
| Periodic | `PeriodicAdvertisingParameters.Builder.setInterval` (1.25 ms units, 80…65519), `setIncludeTxPower`; `AdvertisingSet.setPeriodicAdvertisingParameters/Data/Enabled` | 26 | [S52][S17] |

Documented rules:
- Data length: legacy 31 bytes [S8]; extended "must not exceed
  `BluetoothAdapter.getLeMaximumAdvertisingDataLength`"; for connectable advertising "three bytes will
  be added for flags" [S8]; `getLeMaximumAdvertisingDataLength` returns 0 if extended advertising is
  unsupported [S2].
- "Legacy advertisements can be both connectable and scannable. Non-legacy advertisements can be only
  scannable or only connectable" [S11]. Invalid combinations → `build()` throws
  `IllegalStateException` [S11].
- "Advertising data must be empty if non-legacy scannable advertising is used" [S17].
- `setAnonymous`: periodic advertising cannot be enabled for that set [S11].
- PHY / include-TX-power / anonymous are "used only if legacy mode is not used" [S11].
- "Devices connecting to non-discoverable advertisements cannot initiate bonding" [S11].
- **Is advertising supported at all?** `getBluetoothLeAdvertiser()` "Will return null if Bluetooth is
  turned off or if Bluetooth LE Advertising is not supported on this device" — so null is ambiguous.
  The same page says: "Use `isMultipleAdvertisementSupported()` to check whether LE Advertising is
  supported on this device before calling this method" [S2]. So: read
  `isMultipleAdvertisementSupported()` while the adapter is `STATE_ON`; false → `BleNotSupported`
  for all advertising; true but advertiser null → adapter is off (`BlePoweredOff`).
- Permission: `BLUETOOTH_ADVERTISE` "always enforced" (31+); `BLUETOOTH_ADMIN` ≤ 30 [S8].
  Custom own-address type or directed advertising needs `BLUETOOTH_PRIVILEGED` [S8].
- **Max number of advertising sets: UNCONFIRMED.** No public API returns it [S2]. `TOO_MANY_ADVERTISERS`
  is the only signal [S50]. `capabilities.maxAdvertisingSets` cannot be filled on Android → report
  `null` (unknown) and document.
- **Extended vs legacy check:** extended / periodic / Coded need `isLeExtendedAdvertisingSupported`,
  `isLePeriodicAdvertisingSupported`, `isLeCodedPhySupported`, `isLe2MPhySupported` (26) [S2]; on
  API < 26 only legacy `startAdvertising` exists.
- **Multiple advertisers on API 21–25:** despite its name, `isMultipleAdvertisementSupported()` (21)
  is the documented "is LE advertising supported" check [S2]. **UNCONFIRMED:** how many concurrent
  `startAdvertising` advertisers a device allows (the only signal is `TOO_MANY_ADVERTISERS` [S50]).

### 4.3 L2CAP publishing

`BluetoothAdapter.listenUsingL2capChannel()` / `listenUsingInsecureL2capChannel()` (29) → a
`BluetoothServerSocket` with a system-assigned dynamic PSM, read via `getPsm()` (29); `accept()`
blocks; the PSM is released when the socket closes, Bluetooth turns off or the app exits. "The
mechanism of disclosing the assigned dynamic PSM value to the initiating peer is defined and performed
by the application" [S2][S25]. App-chosen PSMs are **not** possible with these APIs. → Q8.
`listenUsingSocketSettings(BluetoothSocketSettings)` (36) exists; not studied.

---

## 5. Threading and object-lifetime rules (affect the bridge design)

The facts carry sources; the "→" consequences and "must marshal" / "dedicated threads" rules are
*(design inference)*.

- All GATT, scan and advertise results are asynchronous callbacks [S4][S3][S8]. Pre-37 `connectGatt`
  without a `Handler` delivers on a binder thread (**UNCONFIRMED**: not stated on the page); with
  the 26+ `Handler` overload or the 37 `Executor` overload we pick the thread [S5]. The Kotlin layer
  must marshal every callback onto one serial executor before Pigeon.
- `stopScan`, `stopAdvertising`, `stopAdvertisingSet` require the **same callback instance** used to
  start [S3][S8] → keep a map id → callback.
- `BluetoothGatt.close()` must be called for every `connectGatt` [S4][S37].
- L2CAP `connect()`/`accept()`/stream I/O are blocking Java socket calls *(design inference from the
  `BluetoothSocket` / `BluetoothServerSocket` API shape [S24][S25])* → dedicated threads per channel.

---

## 6. Status and error mapping (input for the sealed error hierarchy)

| Native signal | Proposed Dart error |
|---|---|
| `SecurityException` / `ERROR_MISSING_BLUETOOTH_CONNECT_PERMISSION` (6) | `BlePermissionDenied(permission)` [S21] |
| Adapter off / `ERROR_BLUETOOTH_NOT_ENABLED` (1) / null scanner | `BlePoweredOff` [S21][S2] |
| `FEATURE_NOT_SUPPORTED` (11), `SCAN_FAILED_FEATURE_UNSUPPORTED`, `ADVERTISE_FAILED_FEATURE_UNSUPPORTED`, API-level gate | `BleNotSupported(feature)` [S21][S9][S50] |
| `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` (6) and our own guard | `BleScanThrottled(retryAfter)` [S9] |
| `SCAN_FAILED_OUT_OF_HARDWARE_RESOURCES`, `ADVERTISE_FAILED_TOO_MANY_ADVERTISERS` | `BleResourceExhausted` [S9][S50] |
| `ADVERTISE_FAILED_DATA_TOO_LARGE` | `BleAdvertiseDataTooLarge(max)` [S50] |
| `ERROR_GATT_WRITE_REQUEST_BUSY` (201), boolean `false` from a GATT call | `BleBusy` (retryable) [S21][S4] |
| `GATT_INSUFFICIENT_AUTHENTICATION/ENCRYPTION/AUTHORIZATION` | `BleGattError` with `kind: security` [S4] |
| `GATT_CONNECTION_TIMEOUT` (147) / our timer | `BleTimeout` [S4] |
| Disconnect while an op is pending | `BleDisconnected(status)` *(design inference: our queue fails pending ops on `onConnectionStateChange` → disconnected [S6])* |
| Any other status (incl. 133, 257) | `BleGattError(status: raw int)` [S4] |

---

## 7. What `capabilities` must report on Android

| Capability | Android value | Source |
|---|---|---|
| `bleSupported` | `hasSystemFeature(FEATURE_BLUETOOTH_LE)` | [S19] |
| `canToggleAdapter` | `SDK_INT < 33` (and we may choose never) | [S2] |
| `extendedAdvertisingScan` | `SDK_INT >= 26` (`setLegacy(false)`); hardware support **UNCONFIRMED** (no scan-side check; `isLeExtendedAdvertisingSupported` is about advertising) | [S11b][S2] |
| `codedPhyScan` | `SDK_INT >= 26 && isLeCodedPhySupported()` | [S11b][S2] |
| `backgroundScan` | `SDK_INT >= 26` (PendingIntent) | [S3] |
| `scanThrottleLimit` | Unknown on device; plugin-configured guard | [S9] |
| `phy2M`, `phyCoded` | `SDK_INT >= 26 &&` `isLe2MPhySupported()` / `isLeCodedPhySupported()` | [S2] |
| `connectionPriority` | true (21+) | [S4] |
| `connectionParametersEvent` | `SDK_INT >= 37.2` | [S6] |
| `mtuRequest` | true; on 34+ result is always `min(517, remote)` | [S16] |
| `reliableWrite` | true | [S4] |
| `servicesChangedEvent` | `SDK_INT >= 31` | [S6] |
| `clearGattCache` | false (no public API) | [S4] |
| `bond` | true; `removeBond` only `>= 36` with CDM association | [S5][S14] |
| `programmaticPairingResponse` | false (privileged) | [S5] |
| `bondLossEvent` | `SDK_INT >= 36` | [S5] |
| `l2capClient`, `l2capServer` | `SDK_INT >= 29` | [S5][S2] |
| `accessoryPairingUi` | `hasSystemFeature(FEATURE_COMPANION_DEVICE_SETUP)` (26+) | [S13][S14] |
| `devicePresenceObservation` | `SDK_INT >= 31` | [S14] |
| `gattServer` | true (18+) | [S30] |
| `advertising` | `isMultipleAdvertisementSupported()`, read while the adapter is on (not `getBluetoothLeAdvertiser() != null`, which is also null when off) | [S2] |
| `extendedAdvertising`, `periodicAdvertising` | `SDK_INT >= 26 &&` `isLeExtendedAdvertisingSupported()` / `isLePeriodicAdvertisingSupported()` | [S2] |
| `maxAdvertisingDataLength` | 31 legacy, else `getLeMaximumAdvertisingDataLength()` | [S8][S2] |
| `maxAdvertisingSets` | unknown (null) | — |
| `advertiseDiscoverableFlag` | `SDK_INT >= 34` | [S11] |
| `maxConnections` | unknown (null) | — |

---

## 8. Platform matrix check (PLAN §2, Android column)

| Matrix row | Draft | Confirmed? | Correction / note |
|---|---|---|---|
| Adapter state, permissions | ✅ | ✅ | Cannot toggle adapter on 33+ (only ask) |
| Scan with filters | ✅ | ✅ | Name filter is exact match; address filter = public address only |
| Extended-advertising scan | ✅ | ✅ 26+ | ⚠️ below 26 |
| Background scan | ✅ | ⚠️ | 26+ PendingIntent; unfiltered scans stop at screen-off; low-power enforced in background; app process must handle a cold start |
| Connect, multi-device, auto-reconnect | ✅ | ✅ | Limit on simultaneous links undocumented |
| Read, write, notify, indicate, descriptors | ✅ | ✅ | |
| Reliable write | ✅ | ✅ | |
| MTU request | ✅ | ⚠️ 34+ | 34+: always 517 requested once, later requests ignored |
| Connection RSSI | ✅ | ✅ | |
| Bonding / pairing | ✅ | ⚠️ | Create bond yes; remove bond only 36+ with CDM; pairing UI is OS-only |
| Connection priority, PHY | ✅ | ✅ | PHY 26+ and hardware-dependent |
| Bonded / system devices | ✅ | ✅ | |
| L2CAP channels | ✅ | ✅ 29+ | ❌ below 29; dynamic PSM only |
| Background + state restoration | ✅ | ⚠️ | No restoration API; FGS / CDM presence / PendingIntent instead |
| Accessory pairing UI | ✅ | ✅ 26+ | |
| Peripheral: GATT server | ✅ | ✅ | |
| Peripheral: advertising | ✅ | ✅ | Hardware may lack advertising: `isMultipleAdvertisementSupported()` false [S2] |
| Extended / periodic advertising, sets | ✅ | ⚠️ | 26+ and hardware-dependent; max set count unknown |

---

## 9. Matrix changes for G1

Proposed changes to the **Android column** of PLAN.md §2's platform matrix, for the maintainer to
approve at G1. PLAN.md is not edited here. Assumes minSdk 24 (T-008); any gate at or below the final
minSdk disappears.

**Proposed legend split.** Today ⚠️ mixes two different things. Proposal:

- **⚠️ API n+** — *API-gated*: works fully from API level n; below it the call throws
  `BleNotSupported` and `capabilities` says false.
- **⚠️ differs** — *behaviour differs*: available, but the platform changes the semantics (the API
  call works, the result is not what other platforms give).

| Matrix row | Draft | Proposed | Why |
|---|---|---|---|
| Extended-advertising scan | ✅ | ⚠️ API 26+ | `ScanSettings.setLegacy(false)` / `setPhy` added in 26 [S11b] |
| Background scan | ✅ | ⚠️ API 26+ / differs | `PendingIntent` scan 26+ [S3]; unfiltered scans pause at screen-off, low-power forced in background [S3][S7]; cold start with no engine [S29] |
| MTU request | ✅ | ⚠️ differs (API 34+) | 34+ requests 517 once and ignores later requests [S16] |
| Bonding / pairing | ✅ | ⚠️ differs | Bond creation only; pairing UI is OS-driven, PIN/confirm privileged [S5]; remove bond only API 36+ with CDM [S14] |
| L2CAP channels | ✅ | ⚠️ API 29+ | `createL2capChannel` / `listenUsingL2capChannel` added in 29 [S5][S2]; dynamic PSM only |
| Background + state restoration | ✅ | ⚠️ differs | No restoration API; FGS `connectedDevice`, CDM presence (31+), PendingIntent scan instead [S29] |
| Accessory pairing UI | ✅ | ⚠️ API 26+ | `CompanionDeviceManager.associate` added in 26 [S14] (no-op change if minSdk ≥ 26) |
| Extended / periodic advertising, sets | ✅ | ⚠️ API 26+ / hardware | `startAdvertisingSet` 26+ [S8]; needs `isLeExtendedAdvertisingSupported` / `isLePeriodicAdvertisingSupported` true [S2]; max set count unknown |
| Peripheral: advertising | ✅ | ✅ (hardware) | Some devices cannot advertise: `isMultipleAdvertisementSupported()` false [S2] |
| Connection priority, PHY | ✅ | ✅ priority / ⚠️ API 26+ PHY | PHY APIs added in 26 and hardware-dependent [S4][S2] |

All other Android rows stay ✅ (see §8).

---

## 10. Must throw `BleNotSupported` on Android

- Enable/disable adapter on API ≥ 33 [S2].
- Programmatic PIN / passkey confirmation (privileged) [S5].
- `removeBond` unless API ≥ 36 and device is CDM-associated [S14][S5].
- Clearing the GATT cache (no public API) [S4].
- L2CAP client/server on API < 29 [S5][S2].
- Fixed (app-chosen) PSM for L2CAP server [S2].
- PHY set/read, Coded/2M, extended scan, extended/periodic advertising on API < 26 or when the
  `isLe*Supported` check is false [S2][S11b].
- Connection-parameter event below 37.2; subrating (privileged/CDM, 36.1) [S6][S4].
- Advertising with custom own-address type or directed advertising (privileged) [S8].
- Scan filter on random address / IRK (privileged) [S3].
- `onServiceChanged` subscription below 31 → not an error: the stream simply never fires; report
  `capabilities.servicesChangedEvent=false`. (Decide: stream vs throw — Q10.)

---

## 11. Claims not confirmed from an official page

1. Scan throttle numbers (e.g. 5 starts / 30 s) and silent failure before API 33. Only the existence
   of `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` (33) is documented [S9].
2. Long-running scans downgraded to opportunistic after ~30 min.
3. Status 133 (`GATT_ERROR`, 0x85) and its meaning. Not a public constant.
4. "One outstanding GATT operation per connection" as an explicit rule (only `BUSY` / `false` returns
   are documented).
5. Whether write-without-response must also be serialized; congestion/flow-control semantics of
   `GATT_CONNECTION_CONGESTED` and `onCharacteristicWrite` for no-response writes.
6. Automatic long read (Read Blob) / long write (Prepare/Execute) by the stack.
7. Reliable write with the API 33 `writeCharacteristic(c, value, type)` overload.
8. `requestMtu` behaviour for values < 23 or > 517 (below API 34).
9. Timing numbers only: the OS-side direct-connect timeout (~30 s often cited) and `autoConnect=true`
   latency. The modes themselves and the ≤ 28 connect queue are documented [S29]. Matters for Q6:
   time in the OS connect queue eats our connect timeout.
10. Maximum simultaneous LE connections and maximum advertising sets per device.
11. Whether `BluetoothGattConnectionSettings` (37) adds a connect timeout (page not read).
12. Which thread pre-37 GATT callbacks run on without a `Handler`.
13. Automatic pairing when a characteristic needs encryption.
14. Whether the stack persists CCCD subscriptions for bonded clients (server side).
15. Whether `isLe*Supported` / `isMultipleAdvertisementSupported` values are valid while the adapter
    is off (we read them only in `STATE_ON` to be safe).
16. Hardware support check for receiving extended advertising (scan side).
17. How many concurrent `startAdvertising` advertisers a device allows (API 21–25 and later);
    `isMultipleAdvertisementSupported()` is documented only as the "LE advertising supported" check [S2].
18. ~~Runtime check for minor SDK levels~~ — **partly resolved:** `Build.VERSION.SDK_INT_FULL` exists [S53]; the API level that added it (36, per the reference HTML attributes) is not stated in the page text — UNCONFIRMED.
19. The CDM restriction on `requestConnectionPriority` applies to apps targeting a future release
    ("Android D"; level not yet assigned — 36 = `BAKLAVA`, 37 = `CINNAMON_BUN` [S55]). Re-check when
    that level ships.
20. `SecurityException` on FGS start when `connectedDevice` prerequisites are missing (stated only
    generally on the restrictions page).
21. Minimum SDK 24 — assumption pending the baseline ADR (T-008).
22. CDM result type: guide prose (`ScanResult`) vs sample code (`BluetoothDevice`) disagree; the
    reference says `ScanResult` for LE.
23. Core-spec section numbers for ATT_MTU default 23 / max attribute length 512 were not re-read for
    this study [S38].
24. `PendingIntent` mutability for `startScan(…, PendingIntent)`: the system adds the result extras to
    the Intent, which suggests `FLAG_MUTABLE` is required (and must be explicit when targeting 31+).
    No official BLE page states which flag to use [S3]. Test on 31+.
25. Grant behaviour for an app targeting ≤ 30 on a 31+ device (legacy permissions vs "Nearby
    devices"); the reference only states the required permission per target [S3].
26. That `tools:remove="android:usesPermissionFlags"` / `"android:maxSdkVersion"` on `<uses-permission>`
    works as the generic attribute-marker docs describe [S54]. Verify on a build.

---

## 12. Summary table

| Feature | Android API | Min API | Permission (31+ / ≤30) | Notes |
|---|---|---|---|---|
| BLE present | `hasSystemFeature(FEATURE_BLUETOOTH_LE)` | 18 | — | [S19] |
| Adapter state | `getState`, `ACTION_STATE_CHANGED` | 5 | — / `BLUETOOTH` | [S2] |
| Request enable | `ACTION_REQUEST_ENABLE` | 5 | `CONNECT` / `BLUETOOTH` | `enable()` fails on 33+ [S2] |
| Scan | `BluetoothLeScanner.startScan(filters, settings, callback)` | 21 | `SCAN` (+`FINE_LOCATION` unless `neverForLocation`) / `BLUETOOTH_ADMIN` + `FINE_LOCATION` (target 29+) or `COARSE` | Unfiltered scans pause at screen-off [S3] |
| Scan filters (UUID, name, mfr, service data, address) | `ScanFilter.Builder` | 21 | as scan | Address = public only; masks supported [S32] |
| Scan modes | `ScanSettings.setScanMode` | 21 (opportunistic 23) | as scan | Low power forced in background [S7] |
| Scan throttle | `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` | 33 | — | Numbers UNCONFIRMED [S9] |
| Extended adv. scan | `ScanSettings.setLegacy(false)`, `setPhy` | 26 | as scan | Result fields `isLegacy`, PHYs, SID [S11b][S33] |
| Background scan | `startScan(…, PendingIntent)` | 26 | as scan + `BACKGROUND_LOCATION` on 29–30 | Cold-start delivery [S3][S29] |
| Connect | `connectGatt(ctx, autoConnect, cb, TRANSPORT_LE[, phy, handler])` | 23 (26) | `CONNECT` / `BLUETOOTH` | Deprecated 37 → settings overload [S5] |
| Disconnect / close | `disconnect()`, `close()` | 18 | `CONNECT` / `BLUETOOTH` | Always `close()` [S4] |
| Multiple devices | one `BluetoothGatt` each | 18 | as connect | Max undocumented |
| Connection priority | `requestConnectionPriority` | 21 (DCK 34) | `CONNECT` | No ms values documented [S4] |
| Connection params event | `onConnectionUpdated` | 37.2 | `CONNECT` | [S6] |
| PHY | `setPreferredPhy`, `readPhy`, `isLe2M/CodedPhySupported` | 26 | `CONNECT` | [S4][S2] |
| MTU | `requestMtu`, `onMtuChanged` | 21 | `CONNECT` / `BLUETOOTH` | 34+: 517 once, later ignored [S16] |
| RSSI | `readRemoteRssi` | 18 | `CONNECT` / `BLUETOOTH` | [S4] |
| Discover (incl. included services) | `discoverServices`, `getIncludedServices` | 18 | `CONNECT` / `BLUETOOTH` | [S4][S39] |
| Read | `readCharacteristic`, `readDescriptor` | 18 (value cb 33) | `CONNECT` / `BLUETOOTH` | [S4][S6] |
| Write with / without response | `writeCharacteristic(c, value, type) → int` | 33 (boolean form 18) | `CONNECT` / `BLUETOOTH` | `BUSY` code 201 [S4][S21] |
| Notify / indicate | `setCharacteristicNotification` + CCCD write | 18 | `CONNECT` / `BLUETOOTH` | [S4][S41] |
| Long write | stack-handled? | 18 | as write | UNCONFIRMED |
| Reliable write | `begin/execute/abortReliableWrite` | 18 | `CONNECT` / `BLUETOOTH` | [S4] |
| Services changed | `onServiceChanged` | 31 | — | No cache refresh API [S6][S4] |
| Bond | `createBond`, `ACTION_BOND_STATE_CHANGED` | 19 | `CONNECT` / `BLUETOOTH_ADMIN` | OS pairing UI [S5] |
| Remove bond | `CompanionDeviceManager.removeBond(id)` | 36 | `CONNECT` | CDM-associated only [S14] |
| Bond loss | `ACTION_KEY_MISSING` | 36 | `CONNECT` | [S5][S26] |
| Bonded devices | `getBondedDevices` | 5 | `CONNECT` / `BLUETOOTH` | Empty when off [S2] |
| System-connected devices | `BluetoothManager.getConnectedDevices(GATT)` | 18 | `CONNECT` | [S30] |
| L2CAP client | `createL2capChannel(psm)` | 29 | `CONNECT` | LE only, blocking I/O [S5] |
| Background keep-alive | FGS `connectedDevice` | 29 (type mandatory 34) | `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_CONNECTED_DEVICE` (34) + a BT runtime perm; `POST_NOTIFICATIONS` (33) for visible notice | Can't start from background on 31+ w/o exemption [S18][S44][S28] |
| Device presence wake-up | `CompanionDeviceService` + `startObservingDevicePresence` | 31 (new API 36) | `REQUEST_OBSERVE_COMPANION_DEVICE_PRESENCE` | Needs CDM association [S14][S15] |
| Accessory pairing UI | `CompanionDeviceManager.associate` | 26 (executor form 33) | none (no location); feature `companion_device_setup` | Location Services must be on [S13][S14] |
| GATT server | `openGattServer`, `addService` (serial) | 18 | `CONNECT` / `BLUETOOTH` | [S30][S10] |
| Read/write requests | `BluetoothGattServerCallback.on*Request`, `sendResponse` | 18 | `CONNECT` | [S48] |
| Server notify / indicate | `notifyCharacteristicChanged(dev, c, confirm, value)` | 33 (bool 18) | `CONNECT` | Wait for `onNotificationSent`; ≤ 512 B [S10][S48] |
| Subscriber tracking | CCCD writes in `onDescriptorWriteRequest` | 18 | `CONNECT` | Ours to implement |
| Legacy advertising + scan response | `startAdvertising` | 21 | `ADVERTISE` / `BLUETOOTH_ADMIN` | 31 bytes [S8] |
| Extended advertising / sets | `startAdvertisingSet` | 26 | `ADVERTISE` | `isLeExtendedAdvertisingSupported`; max sets unknown [S8][S2] |
| Periodic advertising | `AdvertisingSet.setPeriodicAdvertising*` | 26 | `ADVERTISE` | `isLePeriodicAdvertisingSupported` [S17][S2] |
| L2CAP server | `listenUsingL2capChannel`, `getPsm` | 29 | `CONNECT` | Dynamic PSM only [S2][S25] |

---

## 13. Open questions for the API design

- **Q1 Location vs `neverForLocation`.** Default to `neverForLocation` (fewer prompts, but some beacons
  filtered)? How does an app opt into location-derived scanning — a documented manifest override plus
  a `prepare(scanForLocation: true)` flag?
- **Q2 Adapter toggle.** Drop `enable()/disable()` from the public API entirely (Android 33+ and iOS
  cannot), keep only `requestEnable()` (Android shows a system dialog; iOS → `BleNotSupported`)?
- **Q3 Scan throttle guard.** Default budget and window, configurable? Queue or reject when exceeded?
- **Q4 MTU semantics.** Because Android 34+ ignores the requested size, should `requestMtu(n)` return
  the negotiated MTU and never promise `n`? Should we request 517 automatically on connect?
- **Q5 Background entry point.** How does Dart code receive PendingIntent scan results and
  CompanionDeviceService presence events when no engine is running: headless callback handle, or
  store-and-replay on next launch?
- **Q6 Reconnect strategy.** Core backoff with fresh `connectGatt(autoConnect=false)` vs native
  `autoConnect=true`, or let the user pick per `ReconnectPolicy`?
- **Q7 Foreground service ownership.** Does the plugin ship an optional `connectedDevice` FGS
  (with notification config), or document how apps declare their own?
- **Q8 L2CAP PSM.** Server API returns a dynamic PSM only; is "publish then advertise the PSM in a GATT
  characteristic" a helper we provide, or app responsibility?
- **Q9 Raw status codes.** Expose `androidStatus` on `BleGattError` as a platform-specific field, or a
  generic `nativeCode`?
- **Q10 Unsupported streams.** For event streams that a platform/version cannot produce
  (services-changed < 31, connection-parameters < 37.2, bond-loss < 36): throw on `listen`, or
  return an empty stream and rely on `capabilities`? PLAN says "no silent no-ops", which suggests throw.
- **Q11 Pairing API.** Expose `bond()` / `bondState` stream only, plus `removeBond` gated by
  capability? No PIN APIs at all?
- **Q12 Device identity.** Android exposes MAC address + (35+) address type; iOS exposes UUIDs.
  `DeviceId` must be opaque and platform-defined. Do we expose address type where known?
- **Q13 CDM result.** Return a connectable device id + association id; store associations or let
  the app query `getMyAssociations()`?
- **Q14 Target SDK.** API 37 deprecates the `Context`-based `connectGatt`. When the plugin compiles
  against 37, do we switch to `BluetoothGattConnectionSettings` on 37+ (needs a study of that class)?

---

## 14. Sources

Reference pages were read on 2026-12-10. API levels come from the `data-version-added` attributes in
each page's HTML.

- [S2] https://developer.android.com/reference/android/bluetooth/BluetoothAdapter
- [S3] https://developer.android.com/reference/android/bluetooth/le/BluetoothLeScanner
- [S4] https://developer.android.com/reference/android/bluetooth/BluetoothGatt
- [S5] https://developer.android.com/reference/android/bluetooth/BluetoothDevice
- [S6] https://developer.android.com/reference/android/bluetooth/BluetoothGattCallback
- [S7] https://developer.android.com/reference/android/bluetooth/le/ScanSettings
- [S8] https://developer.android.com/reference/android/bluetooth/le/BluetoothLeAdvertiser
- [S9] https://developer.android.com/reference/android/bluetooth/le/ScanCallback
- [S10] https://developer.android.com/reference/android/bluetooth/BluetoothGattServer
- [S11] https://developer.android.com/reference/android/bluetooth/le/AdvertisingSetParameters.Builder
- [S11b] https://developer.android.com/reference/android/bluetooth/le/ScanSettings.Builder
- [S12] https://developer.android.com/reference/android/companion/AssociationRequest.Builder
- [S13] https://developer.android.com/develop/connectivity/bluetooth/companion-device-pairing
- [S14] https://developer.android.com/reference/android/companion/CompanionDeviceManager
- [S15] https://developer.android.com/reference/android/companion/CompanionDeviceService
- [S16] https://developer.android.com/about/versions/14/behavior-changes-all#mtu-set-to-517
- [S17] https://developer.android.com/reference/android/bluetooth/le/AdvertisingSet
- [S18] https://developer.android.com/develop/background-work/services/fgs/service-types
- [S19] https://developer.android.com/develop/connectivity/bluetooth/bt-permissions
- [S20] https://developer.android.com/reference/android/Manifest.permission
- [S21] https://developer.android.com/reference/android/bluetooth/BluetoothStatusCodes
- [S22] https://developer.android.com/about/versions/15/behavior-changes-15
- [S23] https://developer.android.com/about/versions/12/features/bluetooth-permissions
- [S24] https://developer.android.com/reference/android/bluetooth/BluetoothSocket
- [S25] https://developer.android.com/reference/android/bluetooth/BluetoothServerSocket
- [S26] https://developer.android.com/about/versions/16/behavior-changes-16
- [S27] https://source.android.com/docs/core/connect/bluetooth/ble
- [S28] https://developer.android.com/develop/ui/views/notifications/notification-permission
- [S29] https://developer.android.com/develop/connectivity/bluetooth/ble/background
- [S30] https://developer.android.com/reference/android/bluetooth/BluetoothManager
- [S32] https://developer.android.com/reference/android/bluetooth/le/ScanFilter.Builder
- [S33] https://developer.android.com/reference/android/bluetooth/le/ScanResult
- [S34] https://developer.android.com/about/versions/nougat/android-7.0-changes
- [S35] https://developer.android.com/about/versions/nougat/android-7.0
- [S36] https://developer.android.com/develop/connectivity/bluetooth/ble/find-ble-devices
- [S37] https://developer.android.com/develop/connectivity/bluetooth/ble/connect-gatt-server
- [S38] Bluetooth Core Specification, Vol 3 Part F (ATT) — https://www.bluetooth.com/specifications/specs/core-specification/ (section numbers not re-read)
- [S39] https://developer.android.com/reference/android/bluetooth/BluetoothGattService
- [S40] https://developer.android.com/reference/android/bluetooth/BluetoothGattCharacteristic
- [S41] https://developer.android.com/develop/connectivity/bluetooth/ble/transfer-ble-data
- [S42] Bluetooth SIG Assigned Numbers — https://www.bluetooth.com/specifications/assigned-numbers/ (CCCD 0x2902; not re-read for this study)
- [S43] https://developer.android.com/reference/android/content/pm/ServiceInfo
- [S44] https://developer.android.com/develop/background-work/services/fgs/restrictions-bg-start
- [S45] https://developer.android.com/reference/android/companion/BluetoothLeDeviceFilter.Builder
- [S46] https://developer.android.com/reference/android/companion/CompanionDeviceManager.Callback
- [S47] https://developer.android.com/reference/android/companion/AssociationInfo
- [S48] https://developer.android.com/reference/android/bluetooth/BluetoothGattServerCallback
- [S49] https://developer.android.com/reference/android/bluetooth/le/AdvertiseData.Builder
- [S50] https://developer.android.com/reference/android/bluetooth/le/AdvertiseCallback
- [S51] https://developer.android.com/reference/android/bluetooth/le/AdvertisingSetParameters
- [S52] https://developer.android.com/reference/android/bluetooth/le/PeriodicAdvertisingParameters.Builder
- [S53] https://developer.android.com/reference/android/os/Build.VERSION (`SDK_INT_FULL`)
- [S54] https://developer.android.com/build/manage-manifests (merge rule markers `tools:remove`, `tools:replace`, `tools:node`)
- [S55] https://developer.android.com/reference/android/os/Build.VERSION_CODES (`BAKLAVA` = 36, `CINNAMON_BUN` = 37)
