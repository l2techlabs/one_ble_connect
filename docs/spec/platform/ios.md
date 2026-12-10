# iOS capability study (T-102)

> Phase 1 · Status: done (paper study, not yet checked on a device) · Written: 2026-12-10
> Scope: every feature in PLAN.md §2 (central role, peripheral role, the iOS column of the platform matrix), mapped to Core Bluetooth and AccessorySetupKit.
> Sources: developer.apple.com only (Core Bluetooth reference, the archived Core Bluetooth Programming Guide, Xcode/Info.plist reference, AccessorySetupKit, the WWDC24 AccessorySetupKit session) plus the *Accessory Design Guidelines for Apple Devices* (Release R32 Update 1, 2026-10-30). No other BLE library was consulted (clean room).

**How to read this document**
- `[ref]` links point to the official page, listed in [§11 References](#11-references).
- **Min iOS** is the "introduced" version on Apple's reference page. Our floor is **iOS 13**. Anything that needs more is marked **iOS 14+ / 17+ / 18+ / 27+**.
- **UNCONFIRMED** marks a claim that is widely known or observed but that no official Apple page states. These must be checked on a real iPhone (Phase 4/5) before we rely on them. Full list in [§10](#10-claims-not-confirmed-from-an-official-page).
- "Absent" means the class's full topic list on Apple's reference page contains no such method. That is evidence of absence, not a statement by Apple.

---

## 1. Ground rules that shape the whole API

1. **Two managers, one delegate each.** Central role = `CBCentralManager` + `CBCentralManagerDelegate`; remote devices are `CBPeripheral` + `CBPeripheralDelegate`. Peripheral role = `CBPeripheralManager` + `CBPeripheralManagerDelegate`; remote devices are `CBCentral`. Both managers inherit `CBManager` (`state`, `authorization`). [CBCentralManager] [CBPeripheralManager] [CBManager]
2. **Everything is asynchronous and callback-based**, one delegate callback per request (`readValue` → `peripheral(_:didUpdateValueFor:error:)`, etc.). There is no per-request token: the callback names the characteristic/descriptor. Our Dart queue must therefore allow **one outstanding operation per attribute** (better: per peripheral) so responses can be matched. [readValue-char] [writeValue-char]
3. **Commands only when `poweredOn`.** "You should issue commands to the central manager only when the central manager's state indicates it's powered on." A state below `poweredOn` means scanning stopped and connected peripherals are disconnected; if the state drops below `poweredOff`, all `CBPeripheral` objects become invalid and must be retrieved or discovered again. [didUpdateState]
4. **The app must hold a strong reference to every `CBPeripheral` it wants to use.** "You must retain a local copy of the peripheral if you want to perform commands on it." Deallocating a peripheral implicitly cancels its connection. [didDiscover] [connect]
5. **No timeouts anywhere in Core Bluetooth for connect.** "Attempts to connect to a peripheral don't time out." All timeouts are ours (Dart core), implemented by calling `cancelPeripheralConnection(_:)`. [connect]
6. **Attributes are invalid after disconnect.** "All services, characteristics, and characteristic descriptors a peripheral become invalidated after it disconnects." Our handles must be re-resolved after every reconnect. [didDisconnect]
7. **No Bluetooth in the iOS Simulator** (project knowledge, see CLAUDE.md; Apple's AccessorySetupKit sample only says of itself "you can't run this sample in Simulator — you'll need to run it on a device." [ASK-sample]). Every row below is paper-only until Phase 4/5 runs it on a real iPhone.

---

## 2. Adapter state, authorization, Info.plist

### 2.1 Adapter state
| Native | Min iOS | Notes |
|---|---|---|
| `CBManager.state` : `CBManagerState` (`unknown`, `resetting`, `unsupported`, `unauthorized`, `poweredOff`, `poweredOn`) | 10 | [CBManagerState] |
| `centralManagerDidUpdateState(_:)` (required delegate method) | 5 | Only state-change signal. [didUpdateState] |
| `peripheralManagerDidUpdateState(_:)` | 6 | Same for the peripheral manager. [CBPeripheralManagerDelegate] |

- `unknown` is temporary after init or reset; `resetting` means the connection to the system service was momentarily lost and will come back. [state-unknown] [state-resetting]
- `unsupported` = "this device doesn't support the Bluetooth low energy central or client role." [state-unsupported]
- `unauthorized` = app not authorized for the role. [state-unauthorized]
- **State only exists once a manager has been created.** There is no static "adapter state" query. Creating a manager is expected to trigger the prompt (**UNCONFIRMED**, see 2.2). So our `prepare()`/state stream must lazily create the manager.
- **Power alert:** `CBCentralManagerOptionShowPowerAlertKey` (iOS 7, default **true**) makes the system warn the user if Bluetooth is off when the manager is created. `CBPeripheralManagerOptionShowPowerAlertKey` is the same for the peripheral manager. [ShowPowerAlert] [PM-init-options]
- **No API to turn Bluetooth on** or to open the Bluetooth settings page. Absent from `CBCentralManager`/`CBManager`. → `enableAdapter()` must throw `BleNotSupported` on iOS.

### 2.2 Authorization
| Native | Min iOS | Notes |
|---|---|---|
| `CBManager.authorization` (class property) : `CBManagerAuthorization` | **13.1** | Can be read **before** creating a manager. Initial value `notDetermined`. [authorization-class] |
| `CBManager.authorization` (instance property) | 13.0 | Listed under "Deprecated Properties"; the only option on 13.0 exactly. [authorization-instance] [CBManager] |
| `CBManagerAuthorization`: `notDetermined`, `restricted`, `denied`, `allowedAlways` | 13.0 | `restricted` = user can't change it (e.g. parental controls). [CBManagerAuthorization] [auth-restricted] |
| `CBPeripheralManager.authorizationStatus()` | 7 (legacy) | Pre-iOS 13 peripheral-only API; "Calling this method doesn't prompt the user". Not needed with an iOS 13 floor. [PM-authorizationStatus] |

- **One permission covers both roles.** There is a single Bluetooth permission per app; there is no separate scan/connect/advertise permission as on Android. [NSBluetoothAlways] [CBManagerAuthorization]
- **When the prompt appears:** Apple's general rule: "The first time your app attempts to access a protected resource, the system prompts the person." [protected-access] In practice this is the first creation of a `CBCentralManager` or `CBPeripheralManager`. **UNCONFIRMED** that creating the manager (and nothing earlier/later) is the exact trigger — no Core Bluetooth page says so.
- **No "request permission" API.** iOS has no `requestAuthorization()` for Bluetooth. Our `requestPermission()` on iOS = "create the manager if not yet created, then wait for the first state/authorization update." After a denial the prompt never re-appears; the only path is the Settings app. [protected-access]
- **Denied/restricted shows up as `state == .unauthorized`** together with `authorization == .denied/.restricted`. [state-unauthorized] [authorization-class]

### 2.3 Info.plist keys
| Key | Required when | Source |
|---|---|---|
| `NSBluetoothAlwaysUsageDescription` | Always, if the app uses Bluetooth at all (central **or** peripheral). iOS 13+. | [NSBluetoothAlways] |
| `NSBluetoothPeripheralUsageDescription` | Only for deployment targets below iOS 13. Not needed with our iOS 13 floor. | [NSBluetoothPeripheral] |
| `UIBackgroundModes` → `bluetooth-central` | Background central work (scan, connect, notifications). | [bg-modes] [guide-background] |
| `UIBackgroundModes` → `bluetooth-peripheral` | Background peripheral work (advertise, serve requests). | [bg-modes] [guide-background] |
| `NSAccessorySetupKitSupports` (+ `NSAccessorySetupBluetoothServices`, `NSAccessorySetupBluetoothNames`, `NSAccessorySetupBluetoothCompanyIdentifiers`) | Only if AccessorySetupKit is used (iOS 18+). | [ASK-discovering] [NSAccessorySetupKitSupports] |

- Missing `NSBluetoothAlwaysUsageDescription` → **UNCONFIRMED** that the app is terminated on first Bluetooth use (well known; the official page only says the key "is required").
- The plugin cannot add these keys itself; the app developer must. The setup guide and the example app must show them, and we should detect a missing key at runtime if possible (open question Q1).

---

## 3. Central role

### 3.1 Scanning
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Start/stop scan | `scanForPeripherals(withServices:options:)`, `stopScan()`, `isScanning` (9) | 5 | [scan] [isScanning] |
| Results | `centralManager(_:didDiscover:advertisementData:rssi:)` | 5 | [didDiscover] |
| Duplicates | `CBCentralManagerScanOptionAllowDuplicatesKey` (default false = coalesced) | 5 | [allowDuplicates] |
| Solicited services | `CBCentralManagerScanOptionSolicitedServiceUUIDsKey` — also report peripherals **soliciting** these services | 7 | [solicited] |
| Extended advertising support check | `CBCentralManager.supports(.extendedScanAndConnect)` | **13** | [supports] [extendedScanAndConnect] |

**Filters**
- The **only native filter is service UUID** (`serviceUUIDs`), plus solicited service UUIDs as an option. Apple recommends always passing service UUIDs. [scan]
- **Name, manufacturer data, service data filters: not native.** Must be applied in the Dart core on each result. Absent from Peripheral Scanning Options. [scan-options]
- **Address filter: impossible.** iOS never exposes the Bluetooth address (see 3.2). → `ScanFilter.address` must throw `BleNotSupported` on iOS, or be redefined as a filter on our device id (open question Q3).
- A new `scanForPeripherals` call while scanning **replaces** the previous parameters; there is one scan per manager. Multiple concurrent Dart scans must be merged by the core (union of filters, re-filter in Dart). [scan]

**Scan modes:** there is **no scan-mode / duty-cycle / power setting** on iOS (absent from Peripheral Scanning Options). `allowDuplicates` is the only knob. → `ScanMode` is ignored on iOS and reported as such in `capabilities` (open question Q4).

**Advertisement data** comes as a **parsed dictionary**, not raw bytes. Keys: local name, manufacturer data (`NSData`), service data (`CBUUID → NSData`), service UUIDs, overflow service UUIDs, TX power level, is-connectable, solicited service UUIDs. [adv-keys] [serviceDataKey] [manufacturerDataKey] [isConnectable]
- **No raw advertisement bytes**, no address type, no PHY, no advertising SID, no periodic info, no legacy/extended flag. Absent from Advertisement Data Retrieval Keys. → our `AdvertisementData.raw` must be nullable and documented as `null` on iOS; the advertisement parser can only run on the dictionary.
- Coalescing: with duplicates off, `didDiscover` fires once per new peripheral **and again when its advertisement data changes**. [guide-central-best]
- Scan-response data is merged into the same dictionary. **UNCONFIRMED** (no page states how ADV and SCAN_RSP are merged; the central's active/passive scan choice is not exposed).
- iOS hides iBeacon frames from Core Bluetooth scans — already out of scope in PLAN.md §2. **UNCONFIRMED** from a Core Bluetooth page (documented in Core Location, not checked here).

**Extended advertising (matrix: ⚠️ automatic)**
- There is **no API to request extended / legacy / Coded-PHY scanning**. The only API is the hardware check `supports(.extendedScanAndConnect)` (iOS 13): "The hardware supports extended scans and enhanced connection creation." [extendedScanAndConnect]
- **UNCONFIRMED:** that extended advertisements are delivered through the normal `didDiscover` callback whenever the hardware supports it, and whether LE Coded PHY advertisements are scanned. No official page states either.
- → `capabilities.extendedScan` = `CBCentralManager.supports(.extendedScanAndConnect)`. `ScanOptions.legacyOnly` / `phy` → ignored or `BleNotSupported` (Q4).

**Background scanning (matrix: ⚠️ needs UUID filter)**
- Requires `UIBackgroundModes: bluetooth-central` **and** an explicit `serviceUUIDs` list. [scan]
- In the background `AllowDuplicates` is ignored and results are coalesced into one discovery event per peripheral; if all scanning apps are in the background the scan interval grows, so discovery is slower. [guide-background] [scan]
- Foreground-only apps cannot scan at all in the background. [guide-background]
- → In the background, a scan with no service filter must fail with `BleNotSupported` (or a dedicated error) rather than silently returning nothing (Q5).

**Scan throttle guard:** iOS documents no scan-start rate limit (that's an Android problem). The guard is a no-op on iOS. **UNCONFIRMED** that iOS has no undocumented throttle.

### 3.2 Device identity
- A remote device is identified by `CBPeer.identifier` (a `UUID`): "The first time a local manager encounters a peer, the system assigns the peer a UUID." [CBPeer-identifier]
- **It is not the MAC address.** iOS exposes no address at all. [CBPeer-identifier] [CBPeripheral]
- **UNCONFIRMED:** that the UUID is different per app (and per device), and how long it survives (app reinstall, "Reset Network Settings", forget device). Widely observed, not stated by Apple.
- Peripherals using a changing random address may not match a stored identifier: "the address of the device may have changed since the last time it was discovered by the system ... you must rediscover it." [guide-central-best]
- → Our `DeviceId` must be an **opaque string**. On iOS it is the UUID string; on Android it is the MAC. Never parse it; never compare across platforms or across apps.

### 3.3 Connections
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Connect | `connect(_:options:)` → `centralManager(_:didConnect:)` / `centralManager(_:didFailToConnect:error:)` | 5 | [connect] [didFailToConnect] |
| Disconnect | `cancelPeripheralConnection(_:)` → `centralManager(_:didDisconnectPeripheral:error:)` | 5 | [cancel] [didDisconnect] |
| Connection state | `CBPeripheral.state` : `CBPeripheralState` | 7 | [CBPeripheralState] |
| System auto-reconnect | `CBConnectPeripheralOptionEnableAutoReconnect` → `centralManager(_:didDisconnectPeripheral:timestamp:isReconnecting:error:)` | **17** | [autoReconnect] [didDisconnect-reconnecting] |
| Start delay | `CBConnectPeripheralOptionStartDelayKey` (seconds) | 6 | [startDelay] |
| Alerts for suspended apps | `CBConnectPeripheralOptionNotifyOnConnectionKey` / `...OnDisconnectionKey` / `...OnNotificationKey` | 5–6 | [notifyOnConnection] [notifyOnDisconnection] [notifyOnNotification] |
| Connection RSSI | `readRSSI()` → `peripheral(_:didReadRSSI:error:)` (iOS 8 callback) | 5 | [readRSSI] [didReadRSSI] |

- **Connect never times out**; a pending connect stays pending until the device shows up or we cancel. Failure "usually indicates a transient issue". [connect] [didFailToConnect]
- **Cancel is local only.** Other apps may keep the physical link up; `cancelPeripheralConnection` doesn't guarantee a radio disconnect, but our app sees `didDisconnect`. Pending commands may not complete. [cancel]
- `didDisconnect` has an `error` with the reason, **except** when we called `cancelPeripheralConnection` (error is nil). That's how we tell `disconnect()` apart from link loss. [didDisconnect]
- **Many devices at once:** supported (one `CBPeripheral` per device). The maximum is not documented; `CBError.Code.connectionLimitReached` exists. [CBError-Code]
- **Auto-reconnect policies:**
  - The Dart core implements backoff reconnect on all iOS versions (call `connect` again).
  - A **pending** connect is itself an OS-level "reconnect when in range" that survives backgrounding and, with state restoration, app termination. Apple's door-lock example relies on exactly this. [guide-background]
  - iOS 17+: `CBConnectPeripheralOptionEnableAutoReconnect` lets the system reconnect after a link drop and reports `isReconnecting`. Note: the delegate method's reference page shows "iOS 5.0", which contradicts the option it belongs to (iOS 17). Treat it as iOS 17+. **UNCONFIRMED** which version is correct. (Same kind of mismatch: `peripheralIsReady(toSendWriteWithoutResponse:)` shows iOS 5.0 while its companion `canSendWriteWithoutResponse` is iOS 11; `CBConnectionEventMatchingOption`/`CBConnectionEvent` show iOS 5.0 while every API that uses them, and the option values `peripheralUUIDs`/`serviceUUIDs`, are iOS 13. We treat the companion API's version as the real one.)
  - → Policy `ReconnectPolicy.system` (or similar) only on iOS 17+; otherwise `BleNotSupported` or fall back to Dart backoff (Q6).
- `CBConnectPeripheralOptionEnableTransportBridgingKey` (iOS 13, classic profiles) and `CBConnectPeripheralOptionRequiresANCS` (iOS 13): out of scope (Classic / ANCS). [transportBridging] [requiresANCS]

**Connection priority and PHY (matrix: ❌)**
- **Absent** from `CBCentralManager` and `CBPeripheral` topic lists: no connection-interval/priority request, no PHY read/set, no data-length request. [CBCentralManager] [CBPeripheral]
- The OS negotiates these: Apple devices as central "negotiate optimal data packet lengths", and accept peripheral-initiated connection parameter requests within Apple's limits (interval ≥ 15 ms, multiples of 15 ms, supervision timeout 6–18 s, etc.). [ADG §57.6, §57.7]
- → `requestConnectionPriority()`, `setPreferredPhy()`, `readPhy()` throw `BleNotSupported`; `capabilities.connectionPriority = false`, `capabilities.phy = false`.

**MTU (matrix: ⚠️ read-only)**
- No MTU request API (absent). iOS negotiates the ATT MTU itself and requests a larger-than-default MTU. [ADG §57.11]
- The only readable value is `maximumWriteValueLength(for: .withResponse / .withoutResponse)` (iOS 9): "The maximum amount of data, in bytes, you can send to a characteristic in a single write type." [maxWriteLen]
- No MTU-changed callback (absent from `CBPeripheralDelegate`).
- **UNCONFIRMED:** that `maximumWriteValueLength(.withoutResponse)` equals ATT_MTU − 3 and that `.withResponse` returns 512 (the ATT maximum attribute length). Measure on device.
- → `requestMtu()` throws `BleNotSupported` (or returns the current value without negotiating — Q7). `session.mtu` on iOS = `maximumWriteValueLength(.withoutResponse) + 3`, read after connect; `writeLarge` chunks by `maximumWriteValueLength`.

### 3.4 GATT client
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Discover services | `discoverServices(_:)` → `peripheral(_:didDiscoverServices:)` | 5 | [discoverServices] |
| Included services | `discoverIncludedServices(_:for:)` → `peripheral(_:didDiscoverIncludedServicesFor:error:)` | 5 | [discoverIncluded] |
| Characteristics | `discoverCharacteristics(_:for:)` | 5 | [discoverChars] |
| Descriptors | `discoverDescriptors(for:)` | 5 | [CBPeripheral] |
| Read char / descriptor | `readValue(for:)` → `peripheral(_:didUpdateValueFor:error:)` | 5 | [readValue-char] [readValue-desc] |
| Write char | `writeValue(_:for:type:)` (`.withResponse` → `peripheral(_:didWriteValueFor:error:)`; `.withoutResponse` → no callback) | 5 | [writeValue-char] [writeType] |
| Write descriptor | `writeValue(_:for:)` (descriptor) | 5 | [writeValue-desc] |
| Notify / indicate | `setNotifyValue(_:for:)` → `peripheral(_:didUpdateNotificationStateFor:error:)`, values via `didUpdateValueFor` | 5 | [setNotify] |
| Write-without-response flow control | `canSendWriteWithoutResponse` + `peripheralIsReady(toSendWriteWithoutResponse:)` | **11** (callback page says 5.0, see 3.3) | [canSendWWR] [isReadyWWR] |
| Services changed | `peripheral(_:didModifyServices:)` | 7 | [didModifyServices] |
| Name changes | `peripheralDidUpdateName(_:)` | — | [CBPeripheralDelegate] |

Quirks and limits:
- **Discovery is lazy and filtered.** Passing `nil` discovers everything and is "much slower" than giving UUIDs. Our `discover()` should accept optional UUID filters. [discoverServices] [discoverChars]
- **Some services are hidden.** When third-party apps discover services, iOS filters out GAP, GATT, HID and ANCS services. [ADG §57.14] → our discovered tree will never contain 0x1800/0x1801/0x1812 on iOS; document it, and conformance tests must not expect them.
- **Read and notify share one callback** (`didUpdateValueFor`). A read result and a notification for the same characteristic are indistinguishable. [didUpdateValue] → Dart core must treat a pending read as "the next value event for that characteristic", accepting that a notification may satisfy it. **UNCONFIRMED** how iOS orders these on the wire; check on device.
- **Notify vs indicate is not selectable.** "If the specified characteristic's configuration allows both notifications and indications, calling this method enables notifications only." [setNotify] → `subscribe(mode: indicate)` on a characteristic that supports both throws `BleNotSupported` on iOS (Q8).
- **CCCD cannot be written directly.** `writeValue(_:for: descriptor)` can't be used on the Client Characteristic Configuration descriptor; use `setNotifyValue`. [writeValue-desc] → `writeDescriptor(0x2902)` must be rejected (or mapped to subscribe/unsubscribe).
- **Write without response gives no error** on failure; delivery is "best effort". [writeValue-char] [writeType-withoutResponse]
- **Flow control:** when `canSendWriteWithoutResponse` is false, wait for `peripheralIsReady(toSendWriteWithoutResponse:)`. [canSendWWR] [isReadyWWR] → the core's chunked writer uses this as its credit signal on iOS (iOS 11+, inside our floor).
- **Long writes** are automatic: "When you write with a response, you can write a characteristic value that's longer than permitted when you write without a response." [writeType] Apple accessory guidance mentions ATT Prepare Write being used, with all queued attributes in the same service. [ADG §57.14] **UNCONFIRMED** that a long `.withResponse` write is always sent as Prepare/Execute Write, and the maximum length.
- **Long reads:** **UNCONFIRMED** that `readValue` returns values longer than MTU−1 (Read Blob) automatically. No page states it.
- **Reliable write (matrix: ❌):** `CBCharacteristicWriteType` has only `.withResponse` and `.withoutResponse`; there is no begin/execute/abort API. [writeType] → `beginReliableWrite()` throws `BleNotSupported`; `capabilities.reliableWrite = false`.
- **Signed writes:** `CBCharacteristicProperties.authenticatedSignedWrites` exists as a property flag, but there is no separate signed-write type. [charProperties] Out of scope.
- **Services changed:** `didModifyServices` reports invalidated services (removed, added, or moved). Rediscover with `discoverServices`. [didModifyServices] Apple devices expect accessories to support Service Changed indications. [ADG §57.12.2] → map to our `servicesChanged` event; invalidate handles in the core.
- **Errors:** ATT errors come as `CBATTError.Code` (ATT spec codes, e.g. `insufficientAuthentication`, `insufficientEncryption`, `invalidOffset`, `attributeNotLong`, `prepareQueueFull`); stack errors as `CBError.Code` (`notConnected`, `connectionTimeout`, `peripheralDisconnected`, `connectionFailed`, `connectionLimitReached`, `operationNotSupported`, `peerRemovedPairingInformation` (13.4), `encryptionTimedOut` (13.4), `tooManyLEPairedDevices` (14), `leGattExceededBackgroundNotificationLimit`, `leGattNearBackgroundNotificationLimit`). [CBATTError-Code] [CBError-Code] [peerRemovedPairing] [encryptionTimedOut] [tooManyLEPaired]
  - The two `leGatt...BackgroundNotificationLimit` codes have no description and no availability on Apple's pages. **UNCONFIRMED** what triggers them and from which iOS version.

### 3.5 Bonding and pairing (matrix: ⚠️ OS-driven)
- **No pairing API in Core Bluetooth.** No `createBond`, no bond-state query, no "remove bond". Absent from `CBCentralManager`/`CBPeripheral`.
- **How pairing happens:** the accessory rejects an ATT request with **Insufficient Authentication**; iOS then runs the security procedure, which may show a system dialog. "The accessory should not request pairing until an ATT request is rejected using the Insufficient Authentication error code." [ADG §57.10] [CBATTError-insufficientAuth]
- Accessories should not require pairing for discovery of services/characteristics, only for values. [ADG §57.9]
- Same on our peripheral side: characteristics with `readEncryptionRequired`/`writeEncryptionRequired` permissions (and `notifyEncryptionRequired`/`indicateEncryptionRequired` properties) make iOS pair with the central on access; two iPhones show a passkey dialog. [guide-peripheral-best] [CBAttributePermissions] [notifyEncryptionRequired]
- Pairing-related failures surface as `CBError.peerRemovedPairingInformation`, `encryptionTimedOut`, `tooManyLEPairedDevices`. [CBError-Code]
- **UNCONFIRMED:** what the app sees if the user cancels the pairing dialog (which error, on which callback). Measure on device.
- → `session.pair()` / `createBond()`: on iOS either `BleNotSupported`, or "trigger by reading a known encrypted characteristic" (Q9). `bondState` / `removeBond()` → `BleNotSupported`. `capabilities.explicitPairing = false`.

### 3.6 Bonded and system-connected devices (matrix: ✅, with limits)
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Devices connected to the system | `retrieveConnectedPeripherals(withServices:)` | 7 | [retrieveConnected] |
| Known devices by id | `retrievePeripherals(withIdentifiers:)` | 7 | [retrieveKnown] |

- `retrieveConnectedPeripherals` **requires a service UUID list** (non-optional) and returns peripherals connected to the system (possibly by other apps) that contain any of them. We must still `connect` them locally before use. [retrieveConnected] [guide-central-best]
- `retrievePeripherals(withIdentifiers:)` returns `CBPeripheral` objects for ids we stored earlier — no scan needed. [retrieveKnown] [guide-central-best]
- **There is no "list bonded devices" API** on iOS (absent). → `bondedDevices()` → `BleNotSupported` on iOS; `systemDevices(services:)` and `knownDevices(ids:)` are supported. Apple's suggested reconnect order: known ids → system-connected → scan. [guide-central-best]

### 3.7 L2CAP (central side)
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Open channel | `CBPeripheral.openL2CAPChannel(_ PSM:)` → `peripheral(_:didOpen:error:)` | 11 | [openL2CAP] [didOpen-central] |
| Channel object | `CBL2CAPChannel` — `inputStream`, `outputStream` (Foundation streams), `peer`, `psm` | 11 | [CBL2CAPChannel] [l2cap-inputStream] |

- Must be connected first; PSM must be known. L2CAP channels are not discoverable; Apple defines a GATT characteristic UUID for advertising the PSM: `CBUUIDL2CAPPSMCharacteristicString` = `ABDD3056-28FA-441D-A470-55A75A52553A`, little-endian `UInt16`. [L2CAP-PSM-char] [publishL2CAP]
- Data is exchanged through `InputStream`/`OutputStream`, not Core Bluetooth callbacks. **UNCONFIRMED** (not on the channel page): the streams must be opened and scheduled on a run loop by the app, and the channel closes when the `CBL2CAPChannel` object is released.
- No API to set channel MTU/credits (absent).

### 3.8 Background operation and state restoration (matrix: ✅)
**Background modes** [guide-background] [bg-modes]
- `bluetooth-central`: the app can scan (UUID filter only, coalesced, slower), connect and talk to peripherals in the background; the system wakes it for any central/peripheral delegate callback.
- `bluetooth-peripheral`: the app is woken for read/write/subscribe events and can advertise in the background (limited, see 4.2).
- Without these modes: no background scanning, no advertising, events are queued until foreground; services' dynamic values return errors to remote centrals. Optional per-connection system alerts (`NotifyOn...` keys) can be used instead. [guide-background] [CBPeripheralManager]
- On wake-up the app has "around 10 seconds" to finish; apps that run too long may be throttled or killed. [guide-background]
- **UNCONFIRMED (and important):** if the **user** force-quits the app from the app switcher, the system does not relaunch it for Bluetooth events. Not stated on any page checked.

**State preservation and restoration** (opt-in, iOS 7) [guide-background] [CM-restoration-options]
- Opt in with `CBCentralManagerOptionRestoreIdentifierKey` / `CBPeripheralManagerOptionRestoreIdentifierKey` (a string that must be identical on every launch; unique per manager). [restoreId-central] [restoreId-peripheral]
- On relaunch the system calls `centralManager(_:willRestoreState:)` / `peripheralManager(_:willRestoreState:)` **before** `...DidUpdateState`. [willRestore-central] [willRestore-peripheral] [guide-background]
- What is restored:
  - Central: `CBCentralManagerRestoredStatePeripheralsKey` (connected or pending peripherals, with discovered services, characteristics, descriptors and notification state "when possible"), `...ScanServicesKey` (services being scanned), `...ScanOptionsKey` (scan options). [restored-peripherals] [restored-scanServices] [restored-scanOptions]
  - Peripheral: `CBPeripheralManagerRestoredStateServicesKey` (published services incl. characteristics, descriptors, subscribed centrals), `...AdvertisementDataKey`. [restored-pm-services] [restored-pm-adv]
- If the dictionary is missing items, the app must restore the rest itself. [willRestore-central] [willRestore-peripheral]
- **Scene-based apps** (`UISceneDelegate`): `launchOptions` is always nil, so `UIApplicationLaunchOptionsBluetoothCentralsKey`/`...PeripheralsKey` are not delivered. Apple now says: generate a stable id, persist it (e.g. `UserDefaults`), and pass it on **every** launch. [CM-restoration-options] [restoreId-central] [restoreId-peripheral]
- **Consequence for a Flutter plugin (our inference, not stated by Apple):** the managers must be created **natively at app launch** (in plugin registration), not lazily when Dart first calls us, or the restore callback may be missed. Dart may not be running yet when `willRestoreState` fires, so the native side must buffer the restored state until the Dart side subscribes. **UNCONFIRMED** how long iOS waits for the manager to be created after a background relaunch.
- → Restoration is opt-in in our API (it requires the background mode and a restore id). The restore id should be fixed by the plugin per role (e.g. `com.l2techlabs.one_ble_connect.central`) unless the app overrides it (Q10).

### 3.9 Connection events (`registerForConnectionEvents`)
| Native | Min iOS | Source |
|---|---|---|
| `CBCentralManager.registerForConnectionEvents(options:)` with `CBConnectionEventMatchingOption.peripheralUUIDs` / `.serviceUUIDs` | 13 (type page says 5.0, see 3.3) | [registerConnEvents] [connEventMatching] |
| `centralManager(_:connectionEventDidOccur:for:)` with `CBConnectionEvent.peerConnected` / `.peerDisconnected` | 13 | [connEventDidOccur] [CBConnectionEvent] |

- Apple's text: "Register for an event notification when the central manager makes a connection matching the given options." [registerConnEvents]
- **UNCONFIRMED:** whether this reports connections made by **other apps / the system** (e.g. a device connected in Settings), which is how it is commonly understood. The official pages don't say.
- PLAN.md lists "connection events" under the **peripheral role**. On iOS this API lives on `CBCentralManager`, not `CBPeripheralManager`. `CBPeripheralManagerDelegate` has **no** "central connected/disconnected" callback (absent); our peripheral role only learns about centrals through read/write requests and subscribe/unsubscribe. → see Q11.

---

## 4. Peripheral role

### 4.1 GATT server
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Publish service | `CBPeripheralManager.add(_:)` → `peripheralManager(_:didAdd:error:)` | 6 | [pm-add] |
| Remove | `remove(_:)`, `removeAllServices()` | 6 | [CBPeripheralManager] |
| Characteristics | `CBMutableCharacteristic(type:properties:value:permissions:)`, `subscribedCentrals` (7) | 6 | [CBMutableCharacteristic] [subscribedCentrals] |
| Descriptors | `CBMutableDescriptor(type:value:)` | 6 | [CBMutableDescriptor] [mutableDescriptor-init] |
| Read/write requests | `peripheralManager(_:didReceiveRead:)`, `peripheralManager(_:didReceiveWrite:)`, reply with `respond(to:withResult:)` | 6 | [didReceiveRead] [didReceiveWrite] [respond] |
| Notify / indicate | `updateValue(_:for:onSubscribedCentrals:) -> Bool` + `peripheralManagerIsReady(toUpdateSubscribers:)` | 6 | [updateValue] [isReadyToUpdate] |
| Subscriber tracking | `peripheralManager(_:central:didSubscribeTo:)`, `...didUnsubscribeFrom:` | 6 | [didSubscribe] [didUnsubscribe] |
| Per-central max payload | `CBCentral.maximumUpdateValueLength` | 6 | [maxUpdateLen] |
| Connection latency (peripheral side) | `setDesiredConnectionLatency(_:for:)` (`low`/`medium`/`high`, not guaranteed) | 6 | [setLatency] [CBPeripheralManagerConnectionLatency] |

Limits:
- **Static vs dynamic values:** a characteristic created with a non-nil `value` is cached and served by iOS; `nil` value means "dynamic" and requests come to the delegate. **UNCONFIRMED** detail — the reference pages say the read/write callbacks are for "a characteristic with a dynamic value" [didReceiveRead] [didReceiveWrite] but the rule that a static value must be read-only is not stated on the pages checked.
- After publishing, characteristics and descriptors are cached and **can't be changed**; to change the database, remove and re-add the service. [CBMutableCharacteristic] [CBMutableDescriptor]
- **Included services** must be published first. [pm-add]
- **Only two descriptor types** can be created: Characteristic User Description (0x2901) and Characteristic Presentation Format (0x2904). CCCD and Extended Properties are created by the system. [CBMutableDescriptor] → `addService` with any other descriptor throws `BleNotSupported` on iOS.
- **Reserved services:** third-party apps shall not publish GAP, GATT, HID, Battery, Current Time or ANCS services. [ADG §57.14] → a Battery Service in our peripheral simulator template won't work on iOS; validate and throw.
- **Write requests:** respond exactly once per callback; for an array of requests, respond once using the **first** request; all-or-nothing semantics. [didReceiveWrite] Requests carry `offset` (long reads/writes). [attrequest-offset]
- **Writes without response** to our server: **UNCONFIRMED** whether they arrive through `didReceiveWrite` and whether `respond` must (or must not) be called. Not stated on the pages checked.
- **Notify/indicate:** chosen by the characteristic's properties; there is no per-call choice. `updateValue` returns `false` when the transmit queue is full → wait for `peripheralManagerIsReady(toUpdateSubscribers:)`. Values longer than `maximumUpdateValueLength` are **truncated**. [updateValue] → core must chunk or reject, never send silently truncated data.
- **No indication-confirmation callback** (absent): we can't tell when a central acknowledged an indication. → `notify()` future completes when queued, documented as such on iOS (Q12).
- **No connect/disconnect callback for centrals** and **no API to disconnect a central** (absent from `CBPeripheralManager`/`CBPeripheralManagerDelegate`). → `BlePeripheral.connectedCentrals` can only be "centrals seen via requests or subscriptions"; `disconnectCentral()` → `BleNotSupported`.
- **Background:** without `bluetooth-peripheral`, published services are disabled in the background and remote centrals get errors. [CBPeripheralManager] [guide-background]
- **Peripheral-side connection priority:** `setDesiredConnectionLatency` is the only tuning knob, peripheral role only. Could back a peripheral-side `requestConnectionPriority(central)` on iOS (Q13).

### 4.2 Advertising (matrix: ⚠️ name + UUIDs; extended/periodic/sets ❌)
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Start/stop | `startAdvertising(_:)` → `peripheralManagerDidStartAdvertising(_:error:)`, `stopAdvertising()`, `isAdvertising` | 6 | [startAdv] [didStartAdv] [isAdvertising] |

- **Only two keys are supported:** `CBAdvertisementDataLocalNameKey` and `CBAdvertisementDataServiceUUIDsKey`. "You receive an error if you specify any other keys." [startAdv] [guide-peripheral-best]
- So **no** manufacturer data, service data, TX power, appearance, flags, connectable/non-connectable choice, interval or TX-power setting (absent).
- **Space:** foreground: 28 bytes in the advertising PDU for name + UUIDs; if exhausted, 10 more bytes in the scan response for the local name only. Apple: "these sizes don't include the 2 bytes of header information required for each new data type" — i.e. they count AD **payload** bytes, not the AD length/type headers; UUIDs that don't fit go to an Apple-specific **overflow area**, discoverable only by iOS devices scanning for them explicitly. [startAdv] [overflowKey]
- **Background** (with `bluetooth-peripheral`): local name is not advertised, all service UUIDs go to the overflow area, and the advertising rate may drop. [startAdv] [guide-background]
- Advertising is "best effort" and shared with other apps. [startAdv]
- **Scan response:** not controllable; only used implicitly for the local name overflow. [startAdv]
- **Extended advertising, periodic advertising, multiple advertising sets:** absent. One advertisement per `CBPeripheralManager`. **UNCONFIRMED** what happens with two `CBPeripheralManager` instances advertising at once.
- → `advertise()` with anything beyond name + service UUIDs throws `BleNotSupported` on iOS (no silent drop). `capabilities.advertising` exposes: `manufacturerData=false`, `serviceData=false`, `scanResponse=false`, `extended=false`, `periodic=false`, `maxSets=1`, `maxLegacyPayloadBytes=28` and `maxScanResponseNameBytes=10`, both defined as AD payload bytes **excluding** the 2-byte length/type header of each AD structure. [startAdv]

### 4.3 L2CAP publishing
| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Publish | `publishL2CAPChannel(withEncryption:)` → `peripheralManager(_:didPublishL2CAPChannel:error:)` (gives the PSM) | 11 | [publishL2CAP] [didPublishL2CAP] |
| Incoming channel | `peripheralManager(_:didOpen:error:)` → `CBL2CAPChannel` | 11 | [pm-didOpen] |
| Unpublish | `unpublishL2CAPChannel(_:)` — stops accepting and closes existing channels on that PSM | 11 | [unpublishL2CAP] |

- **The system picks the PSM**; the app can't choose one. The app must tell clients the PSM (e.g. via the `CBUUIDL2CAPPSMCharacteristicString` characteristic). [publishL2CAP] [L2CAP-PSM-char] → our API returns the assigned PSM from `publishL2cap()`; a `psm:` argument is `BleNotSupported` on iOS.

---

## 5. Accessory pairing UI — AccessorySetupKit (iOS 18+)

| Feature | Native | Min iOS | Source |
|---|---|---|---|
| Session | `ASAccessorySession.activate(on:eventHandler:)`, `invalidate()` | 18 | [ASAccessorySession] |
| Picker | `showPicker(for: [ASPickerDisplayItem])`, `ASDiscoveryDescriptor` | 18 | [ASK-discovering] [ASDiscoveryDescriptor] |
| Result | `.accessoryAdded` event → `ASAccessory.bluetoothIdentifier` (a `UUID` for Core Bluetooth) | 18 | [ASAccessory] [ASK-bluetoothIdentifier] |
| Manage | `accessories`, `renameAccessory`, `removeAccessory` | 18 | [ASAccessorySession] [ASK-remove] |
| Migration | `ASMigrationDisplayItem` (with `peripheralIdentifier` = `CBPeer.identifier`) | 18 | [ASK-discovering] |
| HID accessories | `bluetoothHID` support option | **18.4** | [ASAccessorySession] |

**Flow** [ASK-discovering] [WWDC24-10203]
1. Info.plist: `NSAccessorySetupKitSupports = [Bluetooth]` and the three `NSAccessorySetupBluetooth*` arrays (company ids, names, service UUIDs as hex strings). Using a descriptor value not listed there **crashes** the app.
2. Create and activate an `ASAccessorySession`; wait for `.activated`. Previously authorized accessories are in `session.accessories`.
3. Build `ASPickerDisplayItem`s (name, product image, `ASDiscoveryDescriptor`). The descriptor needs a service UUID or company id, plus optional name substring, manufacturer-data blob+mask, service-data blob+mask, and `bluetoothRange = .immediate`.
4. `showPicker` → system UI. On selection: `.accessoryAdded`, then `.pickerDidDismiss`.
5. Use `accessory.bluetoothIdentifier` with `CBCentralManager.retrievePeripherals(withIdentifiers:)` and `connect`.
6. Optional custom filtering (`filterDiscoveryResults`, `.accessoryDiscovered`, `updatePicker`, `finishPickerDiscovery`).

**Relation to `CBCentralManager`** (WWDC24 session, official Apple video) [WWDC24-10203]
- With AccessorySetupKit declared, the app is **not asked for Bluetooth permission**: "Since we declared AccessorySetupKit support in our Info.plist, unlike previous versions of iOS, people will not be asked for permission to use Bluetooth." [WWDC24-10203] The sample's summary says the same: "without requesting permission to use Bluetooth." [ASK-sample]
- Connecting to an ASK-discovered device: "Because the app discovered the device with AccessorySetupKit, connecting to the device won't invoke the TCC or other alerts that the system normally shows when using these system frameworks." (verbatim, "Connect and configure the selected device" section) [ASK-discovering]
- "The CBCentralManager state will only become poweredOn when your app has paired accessories."
- "Only accessories paired with your app will be returned in the scan results."
- Don't create a `CBCentralManager` before migration is complete, or the picker fails. [ASK-discovering]
- **UNCONFIRMED:** whether an app that declares `NSAccessorySetupKitSupports` **and** `NSBluetoothAlwaysUsageDescription` can still do unrestricted scanning after a normal permission grant (i.e. whether the two models mix). And which `CBManagerState`/`authorization` an ASK-only app sees before its first pairing. Both are critical for our `prepare()` contract.

→ API: a separate `AccessoryPairing` (name TBD) API, iOS 18+ only. `capabilities.accessoryPairingUi = iOS >= 18`. On iOS 13–17 → `BleNotSupported`. It returns our normal `DeviceId` so the rest of the API works unchanged. The plugin must not create `CBCentralManager` eagerly if the app uses ASK migration (conflicts with 3.8, see Q14).

---

## 6. Other APIs seen (out of scope, recorded for completeness)
- **Channel Sounding:** `CBCentralManager.Feature.channelSounding`, `CBPeripheral.startChannelSoundingSession(_:)` — **iOS 27**. PLAN.md §2 puts Channel Sounding out of scope. [Feature] [CBPeripheral]
- **ANCS:** `CBPeripheral.ancsAuthorized`, `centralManager(_:didUpdateANCSAuthorizationFor:)`, `CBConnectPeripheralOptionRequiresANCS` (iOS 13). [CBPeripheral] [CBCentralManagerDelegate] [requiresANCS]
- **Classic transport bridging:** `CBConnectPeripheralOptionEnableTransportBridgingKey` (iOS 13), `ASAccessory.bluetoothTransportBridgingIdentifier`. Bluetooth Classic is out of scope. [transportBridging] [ASAccessory]

---

## 7. What the API must expose via `capabilities` or throw as `BleNotSupported` on iOS

**Runtime `capabilities` (iOS values)**
| Capability | iOS value |
|---|---|
| `centralRole`, `peripheralRole` | true (`state != unsupported`) |
| `extendedScan` | `CBCentralManager.supports(.extendedScanAndConnect)` (hardware) |
| `scanModes` | none (ignored) |
| `scanFilterAddress` | false |
| `rawAdvertisementBytes` | false |
| `backgroundScanRequiresServiceFilter` | true |
| `mtuRequest` | false (read-only) |
| `connectionPriority`, `phy` | false |
| `reliableWrite` | false |
| `indicateWhenBothSupported` | false |
| `explicitPairing`, `bondedDeviceList`, `removeBond` | false |
| `systemAutoReconnect` | iOS ≥ 17 |
| `l2capClient`, `l2capServer` | true (iOS 11+, inside floor); `l2capChoosePsm` false |
| `stateRestoration` | true (requires background mode + restore id) |
| `connectionEvents` | true (central-side API, iOS 13) |
| `peripheralCentralConnectCallbacks`, `disconnectCentral`, `indicationConfirmation` | false |
| `advertising.*` | name + service UUIDs only; 28 B; no scan response, extended, periodic; 1 set |
| `serverDescriptorTypes` | 0x2901, 0x2904 only |
| `accessoryPairingUi` | iOS ≥ 18 (HID accessories ≥ 18.4) |
| `enableAdapter` | false |

**Calls that throw `BleNotSupported` on iOS**
`enableAdapter()`; `ScanFilter.address` (unless redefined, Q3); `requestMtu()` (or no-op, Q7); `requestConnectionPriority()` (central); `setPreferredPhy()` / `readPhy()`; `beginReliableWrite()`/`executeReliableWrite()`; `subscribe(mode: indicate)` when both are supported; `writeDescriptor` on CCCD; `createBond()`/`removeBond()`/`bondState`/`bondedDevices()`; `ReconnectPolicy.system` below iOS 17; `advertise()` with manufacturer data, service data, TX power, scan-response data, connectable flag, interval, extended, periodic or a second set; `addService()` with reserved services or unsupported descriptor types; `publishL2cap(psm:)`; `disconnectCentral()`; accessory pairing UI below iOS 18; background scan without a service filter (Q5).

---

## 8. Summary table

| Feature | iOS API | Min iOS | Info.plist / background mode | Notes |
|---|---|---|---|---|
| Adapter state | `CBManager.state`, `centralManagerDidUpdateState` | 10 (enum) | `NSBluetoothAlwaysUsageDescription` | Needs a manager; no enable API; power alert default on |
| Authorization | `CBManager.authorization` (class) | 13.1 (13.0 instance) | `NSBluetoothAlwaysUsageDescription` | One permission for both roles; prompt on first use; no request API |
| Scan | `scanForPeripherals(withServices:options:)`, `didDiscover` | 5 | — | Only service-UUID filter native; one scan per manager |
| Scan options | `AllowDuplicatesKey`, `SolicitedServiceUUIDsKey` | 5 / 7 | — | No scan modes |
| Advertisement data | Advertisement Data Retrieval Keys | 5–7 | — | Parsed dict only, no raw bytes, no address |
| Extended-adv scan | automatic; `supports(.extendedScanAndConnect)` | 13 | — | No legacy/extended/PHY choice |
| Background scan | same scan API | 5 | `bluetooth-central` | Service UUIDs required; duplicates ignored; slower |
| Device id | `CBPeer.identifier` (UUID) | 7 | — | Not a MAC; opaque |
| Connect / disconnect | `connect(_:options:)`, `cancelPeripheralConnection` | 5 | — | No timeout; cancel is local |
| Multi-device | one `CBPeripheral` each | 5 | — | Limit undocumented (`connectionLimitReached`) |
| Auto-reconnect | pending connect; `EnableAutoReconnect` option | 5 / **17** | `bluetooth-central` for background | Dart backoff on all versions |
| Connection priority, PHY | — | ❌ | — | OS-negotiated |
| MTU | `maximumWriteValueLength(for:)` | 9 | — | Read-only; no change callback |
| Connection RSSI | `readRSSI()`, `didReadRSSI` | 5 / 8 | — | |
| Discover services / included / chars / descriptors | `discoverServices`, `discoverIncludedServices`, `discoverCharacteristics`, `discoverDescriptors` | 5 | — | GAP/GATT/HID/ANCS hidden |
| Read / write / descriptors | `readValue(for:)`, `writeValue(_:for:type:)`, `writeValue(_:for:)` | 5 | — | CCCD not writable directly |
| Write w/o response flow control | `canSendWriteWithoutResponse`, `peripheralIsReady(toSendWriteWithoutResponse:)` | 11 | — | No error on failure |
| Long write | automatic with `.withResponse` | 5 | — | Mechanism unconfirmed |
| Reliable write | — | ❌ | — | |
| Notify / indicate | `setNotifyValue(_:for:)` | 5 | `bluetooth-central` for background | Notify wins if both supported |
| Services changed | `peripheral(_:didModifyServices:)` | 7 | — | Rediscover |
| Bonding / pairing | OS-driven via Insufficient Authentication | — | — | No API; errors 13.4/14 |
| Bonded / system devices | `retrieveConnectedPeripherals(withServices:)`, `retrievePeripherals(withIdentifiers:)` | 7 | — | No bonded list |
| L2CAP client | `openL2CAPChannel`, `CBL2CAPChannel` | 11 | — | Streams; PSM via app protocol |
| State restoration | `...RestoreIdentifierKey`, `willRestoreState` | 7 | `bluetooth-central` / `bluetooth-peripheral` | Create manager at launch; persist id (scene apps) |
| Connection events | `registerForConnectionEvents(options:)`, `connectionEventDidOccur` | 13 | — | Central-manager API |
| Accessory pairing UI | `ASAccessorySession`, `ASDiscoveryDescriptor`, `ASAccessory.bluetoothIdentifier` | **18** (HID 18.4) | `NSAccessorySetupKitSupports` + 3 `NSAccessorySetupBluetooth*` keys | No BT prompt; scan sees only paired accessories |
| GATT server | `add(_:)`, `CBMutableCharacteristic`, `CBMutableDescriptor`, `respond(to:withResult:)` | 6 | `bluetooth-peripheral` for background | 2 descriptor types; reserved services; immutable after publish |
| Server notify / indicate | `updateValue(_:for:onSubscribedCentrals:)`, `peripheralManagerIsReady(toUpdateSubscribers:)` | 6 | `bluetooth-peripheral` | Truncates to `maximumUpdateValueLength`; no confirmation |
| Subscriber tracking | `didSubscribeTo` / `didUnsubscribeFrom`, `subscribedCentrals` | 6 / 7 | — | No central connect/disconnect events |
| Peripheral connection latency | `setDesiredConnectionLatency(_:for:)` | 6 | — | Not guaranteed |
| Legacy advertising | `startAdvertising(_:)` | 6 | `bluetooth-peripheral` for background | Name + service UUIDs only; 28 B + 10 B name; overflow area |
| Scan response | implicit (name only) | 6 | — | Not controllable |
| Extended / periodic / sets | — | ❌ | — | |
| L2CAP publish | `publishL2CAPChannel(withEncryption:)`, `didPublishL2CAPChannel`, `didOpen` | 11 | — | System-assigned PSM |

---

## 9. Open questions for the API design

- **Q1 — Missing Info.plist key.** Can the native side detect a missing `NSBluetoothAlwaysUsageDescription` (read `Bundle.main.infoDictionary`) and throw a typed error before iOS terminates the app? Proposed: yes, check before creating any manager.
- **Q2 — Lazy vs eager manager creation.** Eager creation at plugin registration is needed for state restoration (3.8) but is expected to trigger the permission prompt at app start (UNCONFIRMED, see 2.2), and breaks AccessorySetupKit migration (5). Proposed: create eagerly **only** if the app opted into restoration (e.g. an Info.plist flag or a restore id key we read natively); otherwise lazily on first Dart call.
- **Q3 — Address filter.** Throw `BleNotSupported` on iOS, or define `ScanFilter.deviceIds` (opaque ids) as the cross-platform filter and keep `address` Android-only?
- **Q4 — Scan modes and extended/PHY scan options.** Ignore silently with a `capabilities` flag, or throw? PLAN.md says "no silent no-ops", which argues for throwing on any non-default value.
- **Q5 — Background scan without filter.** Throw at `scan()` time when the app is in the background (or might be backgrounded), or only document it? We can know the app state natively.
- **Q6 — `ReconnectPolicy`.** Expose an OS-level policy (pending connect / iOS 17 `EnableAutoReconnect`) next to the Dart backoff policy? How do they combine with our connect timeout (a pending connect never times out)?
- **Q7 — `requestMtu()` on iOS.** Throw, or return the current effective MTU (a request that "succeeds" with whatever iOS negotiated)? Android returns the negotiated value too, so "return current" may be more portable.
- **Q8 — Indicate vs notify.** Should `subscribe()` take a mode at all? On iOS it can't be chosen when both are supported.
- **Q9 — `pair()` on iOS.** Offer "pair by touching an encrypted characteristic" as a helper, or `BleNotSupported` only?
- **Q10 — Restore identifiers.** Plugin-fixed per role vs app-supplied; how restored peripherals/subscriptions are surfaced to Dart when the engine starts later than the native callback.
- **Q11 — "Connection events" in the peripheral role.** iOS has none for `CBPeripheralManager`. Do we redefine the PLAN item as "central-side system connection events" (`registerForConnectionEvents`) or mark peripheral connection events ❌ on iOS?
- **Q12 — `notify()` completion semantics.** "Queued" vs "delivered/confirmed". iOS can only offer "queued".
- **Q13 — Peripheral-side connection priority.** Expose `setDesiredConnectionLatency` as a peripheral-role call? Android has no exact equivalent for the server side.
- **Q14 — AccessorySetupKit vs normal permission.** If the app uses ASK, our `prepare()` must not show a Bluetooth permission prompt and must accept "poweredOn only after first pairing". Need device tests before the API contract is fixed.
- **Q15 — Read/notify ambiguity.** Is "a pending read may be satisfied by a notification" acceptable in `behavior.md`, or should reads on a subscribed characteristic be rejected/serialized differently?
- **Q16 — Truncation on server notify.** Reject values longer than `maximumUpdateValueLength` per central, or chunk them? Never let iOS truncate silently.

---

## 10. Claims not confirmed from an official page

Each needs a device check in Phase 4/5 (add to the conformance or manual list):
1. `CBPeer.identifier` is per-app and differs between apps/devices; its lifetime across reinstall/reset.
2. Creating a `CBCentralManager`/`CBPeripheralManager` is the exact trigger of the Bluetooth permission prompt.
3. A missing `NSBluetoothAlwaysUsageDescription` terminates the app.
4. Extended advertisements (and LE Coded PHY ones) are delivered through the normal `didDiscover` when supported.
5. How ADV and SCAN_RSP data are merged in `advertisementData`; active vs passive scanning.
6. iOS hides iBeacon frames from Core Bluetooth (stated in PLAN.md; not checked on an Apple page in this study).
7. iOS applies no undocumented scan-start throttle.
8. `maximumWriteValueLength(.withoutResponse)` = ATT_MTU − 3; `.withResponse` = 512.
9. Long `.withResponse` writes always use Prepare/Execute Write; long reads use Read Blob automatically; maximum lengths.
10. Ordering between a pending read result and a notification on the same characteristic.
11. Meaning and minimum iOS of `CBError.leGattExceededBackgroundNotificationLimit` / `leGattNearBackgroundNotificationLimit`.
12. Which error/callback the app gets when the user cancels or rejects the pairing dialog.
13. Minimum iOS of `centralManager(_:didDisconnectPeripheral:timestamp:isReconnecting:error:)` (page says 5.0; its option is 17.0).
14. `CBL2CAPChannel` streams must be opened/scheduled by the app; channel closes when the object is released.
15. A user force-quit stops background relaunch and state restoration.
16. How long iOS waits for the restored manager to be re-created after a background relaunch.
17. `registerForConnectionEvents` reports connections made by other apps/the system.
18. Static (non-nil value) server characteristics must be read-only; whether write-without-response requests reach `didReceiveWrite` and need `respond`.
19. Behaviour with two `CBPeripheralManager` instances advertising at once.
20. AccessorySetupKit: whether ASK and normal Bluetooth permission can be mixed in one app; the `state`/`authorization` an ASK-only app sees before the first pairing.
21. Reference-page availability mismatches: `peripheralIsReady(toSendWriteWithoutResponse:)` (page: iOS 5.0; companion `canSendWriteWithoutResponse`: iOS 11) and `CBConnectionEventMatchingOption`/`CBConnectionEvent` (page: iOS 5.0; all APIs using them and the option values: iOS 13). We assume the later version.
22. Still to spot-check before G1 (not a device check, a second reading): every `[ADG §57.x]` citation against the PDF section text, and the `leGattExceededBackgroundNotificationLimit` / `leGattNearBackgroundNotificationLimit` / `connectionLimitReached` error codes (names taken from the `CBError.Code` topic list; their pages have no description or availability).

---

## 10a. Matrix changes for G1

Proposed changes to the iOS column of PLAN.md §2 "Platform matrix", for the maintainer to approve at G1. PLAN.md itself is not edited here.

| Row | Now | Proposed | Why |
|---|---|---|---|
| Scan with filters | ✅ | ⚠️ | No address filter (iOS has no address). Only service UUID is native; name, manufacturer-data and service-data filters run in Dart. See 3.1, Q3. |
| Bonded / system devices | ✅ | ⚠️ | No bonded-device list. Only system-connected (`retrieveConnectedPeripherals`, needs service UUIDs) and known-by-id (`retrievePeripherals`). See 3.6. |
| Connection priority, PHY | ❌ | ❌ (central) + note | Still ❌ for the central role. Note: the peripheral role has `setDesiredConnectionLatency(_:for:)` (low/medium/high, not guaranteed). See 4.1, Q13. |
| **New row:** Peripheral: connection events (central connected/disconnected) | — | ❌ | `CBPeripheralManagerDelegate` has no connect/disconnect callback; only subscribe/unsubscribe and requests. The central-side `registerForConnectionEvents` (iOS 13) is a different feature. See 3.9, Q11. |

---

## 11. References

Core Bluetooth reference (all `https://developer.apple.com/documentation/corebluetooth/...`):

[CBCentralManager]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager
[CBCentralManagerDelegate]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate
[CBPeripheral]: https://developer.apple.com/documentation/corebluetooth/cbperipheral
[CBPeripheralDelegate]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate
[CBPeripheralManager]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager
[CBPeripheralManagerDelegate]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate
[CBManager]: https://developer.apple.com/documentation/corebluetooth/cbmanager
[CBManagerState]: https://developer.apple.com/documentation/corebluetooth/cbmanagerstate
[state-unknown]: https://developer.apple.com/documentation/corebluetooth/cbmanagerstate/unknown
[state-resetting]: https://developer.apple.com/documentation/corebluetooth/cbmanagerstate/resetting
[state-unsupported]: https://developer.apple.com/documentation/corebluetooth/cbmanagerstate/unsupported
[state-unauthorized]: https://developer.apple.com/documentation/corebluetooth/cbmanagerstate/unauthorized
[CBManagerAuthorization]: https://developer.apple.com/documentation/corebluetooth/cbmanagerauthorization
[auth-restricted]: https://developer.apple.com/documentation/corebluetooth/cbmanagerauthorization/restricted
[authorization-class]: https://developer.apple.com/documentation/corebluetooth/cbmanager/authorization-swift.type.property
[authorization-instance]: https://developer.apple.com/documentation/corebluetooth/cbmanager/authorization-swift.property
[PM-authorizationStatus]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/authorizationstatus()
[didUpdateState]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanagerdidupdatestate(_:)
[ShowPowerAlert]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionshowpoweralertkey
[PM-init-options]: https://developer.apple.com/documentation/corebluetooth/peripheral-manager-initialization-options
[scan]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:)
[scan-options]: https://developer.apple.com/documentation/corebluetooth/peripheral-scanning-options
[isScanning]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/isscanning
[allowDuplicates]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerscanoptionallowduplicateskey
[solicited]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerscanoptionsolicitedserviceuuidskey
[didDiscover]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:diddiscover:advertisementdata:rssi:)
[adv-keys]: https://developer.apple.com/documentation/corebluetooth/advertisement-data-retrieval-keys
[serviceDataKey]: https://developer.apple.com/documentation/corebluetooth/cbadvertisementdataservicedatakey
[manufacturerDataKey]: https://developer.apple.com/documentation/corebluetooth/cbadvertisementdatamanufacturerdatakey
[isConnectable]: https://developer.apple.com/documentation/corebluetooth/cbadvertisementdataisconnectable
[overflowKey]: https://developer.apple.com/documentation/corebluetooth/cbadvertisementdataoverflowserviceuuidskey
[supports]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/supports(_:)
[Feature]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/feature
[extendedScanAndConnect]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/feature/extendedscanandconnect
[CBPeer-identifier]: https://developer.apple.com/documentation/corebluetooth/cbpeer/identifier
[connect]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/connect(_:options:)
[cancel]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/cancelperipheralconnection(_:)
[didFailToConnect]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:didfailtoconnect:error:)
[didDisconnect]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:diddisconnectperipheral:error:)
[didDisconnect-reconnecting]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:diddisconnectperipheral:timestamp:isreconnecting:error:)
[autoReconnect]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionenableautoreconnect
[startDelay]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionstartdelaykey
[notifyOnConnection]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionnotifyonconnectionkey
[notifyOnDisconnection]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionnotifyondisconnectionkey
[notifyOnNotification]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionnotifyonnotificationkey
[transportBridging]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionenabletransportbridgingkey
[requiresANCS]: https://developer.apple.com/documentation/corebluetooth/cbconnectperipheraloptionrequiresancs
[CBPeripheralState]: https://developer.apple.com/documentation/corebluetooth/cbperipheralstate
[readRSSI]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/readrssi()
[didReadRSSI]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate/peripheral(_:didreadrssi:error:)
[maxWriteLen]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/maximumwritevaluelength(for:)
[discoverServices]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/discoverservices(_:)
[discoverIncluded]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/discoverincludedservices(_:for:)
[discoverChars]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/discovercharacteristics(_:for:)
[readValue-char]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/readvalue(for:)-6u2kr
[readValue-desc]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/readvalue(for:)-91hhp
[didUpdateValue]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate/peripheral(_:didupdatevaluefor:error:)-1xyna
[writeValue-char]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue(_:for:type:)
[writeValue-desc]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/writevalue(_:for:)
[writeType]: https://developer.apple.com/documentation/corebluetooth/cbcharacteristicwritetype
[writeType-withoutResponse]: https://developer.apple.com/documentation/corebluetooth/cbcharacteristicwritetype/withoutresponse
[canSendWWR]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/cansendwritewithoutresponse
[isReadyWWR]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate/peripheralisready(tosendwritewithoutresponse:)
[setNotify]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/setnotifyvalue(_:for:)
[didModifyServices]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate/peripheral(_:didmodifyservices:)
[charProperties]: https://developer.apple.com/documentation/corebluetooth/cbcharacteristicproperties
[notifyEncryptionRequired]: https://developer.apple.com/documentation/corebluetooth/cbcharacteristicproperties/notifyencryptionrequired
[CBError-Code]: https://developer.apple.com/documentation/corebluetooth/cberror-swift.struct/code
[CBATTError-Code]: https://developer.apple.com/documentation/corebluetooth/cbatterror-swift.struct/code
[CBATTError-insufficientAuth]: https://developer.apple.com/documentation/corebluetooth/cbatterror-swift.struct/code/insufficientauthentication
[peerRemovedPairing]: https://developer.apple.com/documentation/corebluetooth/cberror-swift.struct/code/peerremovedpairinginformation
[encryptionTimedOut]: https://developer.apple.com/documentation/corebluetooth/cberror-swift.struct/code/encryptiontimedout
[tooManyLEPaired]: https://developer.apple.com/documentation/corebluetooth/cberror-swift.struct/code/tooManyLEPairedDevices
[retrieveConnected]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/retrieveconnectedperipherals(withservices:)
[retrieveKnown]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/retrieveperipherals(withidentifiers:)
[openL2CAP]: https://developer.apple.com/documentation/corebluetooth/cbperipheral/openl2capchannel(_:)
[didOpen-central]: https://developer.apple.com/documentation/corebluetooth/cbperipheraldelegate/peripheral(_:didopen:error:)
[CBL2CAPChannel]: https://developer.apple.com/documentation/corebluetooth/cbl2capchannel
[l2cap-inputStream]: https://developer.apple.com/documentation/corebluetooth/cbl2capchannel/inputstream
[L2CAP-PSM-char]: https://developer.apple.com/documentation/corebluetooth/cbuuidl2cappsmcharacteristicstring
[publishL2CAP]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/publishl2capchannel(withencryption:)
[didPublishL2CAP]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:didpublishl2capchannel:error:)
[pm-didOpen]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:didopen:error:)
[unpublishL2CAP]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/unpublishl2capchannel(_:)
[CM-restoration-options]: https://developer.apple.com/documentation/corebluetooth/central-manager-state-restoration-options
[restoreId-central]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanageroptionrestoreidentifierkey
[restoreId-peripheral]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanageroptionrestoreidentifierkey
[willRestore-central]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:willrestorestate:)
[willRestore-peripheral]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:willrestorestate:)
[restored-peripherals]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerrestoredstateperipheralskey
[restored-scanServices]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerrestoredstatescanserviceskey
[restored-scanOptions]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerrestoredstatescanoptionskey
[restored-pm-services]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerrestoredstateserviceskey
[restored-pm-adv]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerrestoredstateadvertisementdatakey
[registerConnEvents]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/registerforconnectionevents(options:)
[connEventMatching]: https://developer.apple.com/documentation/corebluetooth/cbconnectioneventmatchingoption
[connEventDidOccur]: https://developer.apple.com/documentation/corebluetooth/cbcentralmanagerdelegate/centralmanager(_:connectioneventdidoccur:for:)
[CBConnectionEvent]: https://developer.apple.com/documentation/corebluetooth/cbconnectionevent
[pm-add]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/add(_:)
[CBMutableCharacteristic]: https://developer.apple.com/documentation/corebluetooth/cbmutablecharacteristic
[subscribedCentrals]: https://developer.apple.com/documentation/corebluetooth/cbmutablecharacteristic/subscribedcentrals
[CBMutableDescriptor]: https://developer.apple.com/documentation/corebluetooth/cbmutabledescriptor
[mutableDescriptor-init]: https://developer.apple.com/documentation/corebluetooth/cbmutabledescriptor/init(type:value:)
[CBAttributePermissions]: https://developer.apple.com/documentation/corebluetooth/cbattributepermissions
[didReceiveRead]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:didreceiveread:)
[didReceiveWrite]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:didreceivewrite:)
[respond]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/respond(to:withresult:)
[attrequest-offset]: https://developer.apple.com/documentation/corebluetooth/cbattrequest/offset
[updateValue]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/updatevalue(_:for:onsubscribedcentrals:)
[isReadyToUpdate]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanagerisready(toupdatesubscribers:)
[didSubscribe]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:central:didsubscribeto:)
[didUnsubscribe]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanager(_:central:didunsubscribefrom:)
[maxUpdateLen]: https://developer.apple.com/documentation/corebluetooth/cbcentral/maximumupdatevaluelength
[setLatency]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/setdesiredconnectionlatency(_:for:)
[CBPeripheralManagerConnectionLatency]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerconnectionlatency
[startAdv]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/startadvertising(_:)
[didStartAdv]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanagerdelegate/peripheralmanagerdidstartadvertising(_:error:)
[isAdvertising]: https://developer.apple.com/documentation/corebluetooth/cbperipheralmanager/isadvertising

Info.plist, background modes, privacy:

[NSBluetoothAlways]: https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothalwaysusagedescription
[NSBluetoothPeripheral]: https://developer.apple.com/documentation/bundleresources/information-property-list/nsbluetoothperipheralusagedescription
[bg-modes]: https://developer.apple.com/documentation/xcode/configuring-background-execution-modes
[protected-access]: https://developer.apple.com/documentation/uikit/requesting-access-to-protected-resources

Core Bluetooth Programming Guide (archive, 2013):

[guide-background]: https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html
[guide-central-best]: https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/BestPracticesForInteractingWithARemotePeripheralDevice/BestPracticesForInteractingWithARemotePeripheralDevice.html
[guide-peripheral-best]: https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/BestPracticesForSettingUpYourIOSDeviceAsAPeripheral/BestPracticesForSettingUpYourIOSDeviceAsAPeripheral.html

AccessorySetupKit:

[ASK-discovering]: https://developer.apple.com/documentation/accessorysetupkit/discovering-and-configuring-accessories
[ASK-sample]: https://developer.apple.com/documentation/accessorysetupkit/setting-up-and-authorizing-a-bluetooth-accessory
[ASAccessorySession]: https://developer.apple.com/documentation/accessorysetupkit/asaccessorysession
[ASAccessory]: https://developer.apple.com/documentation/accessorysetupkit/asaccessory
[ASK-bluetoothIdentifier]: https://developer.apple.com/documentation/accessorysetupkit/asaccessory/bluetoothidentifier
[ASDiscoveryDescriptor]: https://developer.apple.com/documentation/accessorysetupkit/asdiscoverydescriptor
[ASK-remove]: https://developer.apple.com/documentation/accessorysetupkit/asaccessorysession/removeaccessory(_:completionhandler:)
[NSAccessorySetupKitSupports]: https://developer.apple.com/documentation/bundleresources/information-property-list/nsaccessorysetupkitsupports
[WWDC24-10203]: https://developer.apple.com/videos/play/wwdc2024/10203/

Accessory Design Guidelines (cited as `[ADG §n]`, chapter 57 "Bluetooth Low Energy (BLE)", Release R32 Update 1, 2026-10-30): https://developer.apple.com/accessories/Accessory-Design-Guidelines.pdf

Bluetooth SIG: Apple's pages cite the Bluetooth Core Specification (e.g. Vol 3 Part F §3.4.1.1 for ATT error codes, Vol 3 Part C §11 for advertising data format): https://www.bluetooth.com/specifications/specs/core-specification/ — no SIG page was needed to confirm an iOS behaviour in this study.
