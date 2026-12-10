# one_ble_connect — Behaviour contract

Status: **draft for G1** · Task: T-103 · Companion to `api.md`.

Every rule here is the same on every platform unless a platform note says otherwise. Each rule has an
id (`B-…`) so conformance scenarios (`conformance.md`) and tests can point at it. "Core" means the
pure-Dart core layer; "native" means the Kotlin/Swift platform layer.

---

## 1. Lifecycle and threading

- **B-LC-1** All public futures complete and all stream events are delivered on the Dart isolate that
  called the API, in the order the native side produced them. Native code marshals every OS callback
  onto one serial queue per manager before sending it to Dart (Android: OS callbacks may arrive on
  binder threads; iOS: managers use one private serial queue).
- **B-LC-2** Native managers are created lazily on the first call that needs them, except when
  `BleRestoration.enable()` ran at startup (iOS must create managers with a restore id at launch).
- **B-LC-3** Hot restart / engine detach: native closes every connection, scan, advertising set,
  GATT server and L2CAP channel it opened for that engine. A fresh Dart side never inherits handles
  (except restored state, §9).
- **B-LC-4** Capabilities are computed once and refreshed whenever the adapter reaches `poweredOn`.

## 2. Adapter and permissions

- **B-AD-1** `states` emits the current state first, then every change, de-duplicated.
- **B-AD-2** Any operation that needs the radio, called while not `poweredOn`, fails immediately
  with `BlePoweredOff` (or `BlePermissionDenied` when `unauthorized`). Nothing waits for the radio.
- **B-AD-3** When the adapter leaves `poweredOn`: scans end with a `BlePoweredOff` error event and
  close; sessions go to `closed` (reconnect policies resume only after `poweredOn` returns —
  `ReconnectPolicy.system` sessions stay open in `reconnecting`); advertising sets and GATT servers
  are torn down and reported via their streams.
- **B-AD-4** `prepare()` never throws for expected states; it returns `BleReadiness`. It throws only
  `BleMisconfigured` (missing `NSBluetoothAlwaysUsageDescription`, missing manifest permission,
  app target SDK < 31 [D-1]) — detected before touching the OS so the app is not terminated.
- **B-AD-5** iOS: `requestPermissions` creates the manager (first use triggers the prompt) and
  completes when `authorization` leaves `notDetermined`.

## 3. Scanning

- **B-SC-1** One scan per app. Listening to a second `scan()` while one runs emits
  `BleScanInProgress` as its only event and closes. Cancelling the subscription stops the native scan; the future of the next `scan()` start
  is ordered after the stop.
- **B-SC-2** The stream is single-subscription. It closes normally after `timeout`.
- **B-SC-3** Filters: OR across `filters`, AND within one. Filters the platform cannot apply natively
  are applied in the core; results are identical either way. An empty filter list matches all.
- **B-SC-4** `allowDuplicates: false` emits a device once, then again only when its advertisement
  data changes or after `duplicateWindow` (if set). `true` passes every report; on iOS in the
  background duplicates are coalesced by the OS (documented).
- **B-SC-5** Android scan-throttle guard: the core counts scan starts in a sliding window. Over budget
  → `wait` delays the native start until the budget allows (stream stays open, emits nothing yet);
  `fail` → stream error `BleScanThrottled(retryAfter)`. Native `SCAN_FAILED_SCANNING_TOO_FREQUENTLY`
  maps to the same error.
- **B-SC-6** A scan failure (native error) is delivered as one error event, then the stream closes.

## 4. Connections and sessions

- **B-CN-1** `connect(id)` with an open session for `id` returns that same session (no second link).
  Concurrent `connect(id)` calls share one attempt.
- **B-CN-2** `connect` completes when the link is up **and** (by default) the MTU request and service
  discovery finished. Any of these failing fails `connect` and closes the attempt.
- **B-CN-3** Timeout: the core cancels the native attempt (`disconnect` + `close` on Android,
  `cancelPeripheralConnection` on iOS) and throws `BleTimeout(operation: 'connect')`. Time spent in
  the OS connection queue counts (Android ≤ 9 serialises connection requests).
- **B-CN-4** Session states: `connecting → connected → (disconnecting →) closed`, plus
  `connected → reconnecting → connected` under a reconnect policy. `closed` is terminal; `states`
  completes after emitting it.
- **B-CN-5** Unexpected disconnect with `ReconnectPolicy.none` → `closed`. With `backoff` →
  `reconnecting`, new attempts with exponential backoff + jitter, then `connected` (GATT is
  rediscovered, subscriptions re-established) or `closed` after `maxAttempts`. With `system` → the OS
  pending connection is kept; no timeout.
- **B-CN-6** `disconnect()` is idempotent and always ends in `closed`; it also cancels reconnects.
- **B-CN-7** Android: every `BluetoothGatt` is `close()`d exactly once when its session closes.
- **B-CN-8** Multiple sessions are independent; one device's failure never affects another's queue.

## 5. Operation queue (per session)

- **B-Q-1** All GATT operations of a session (read, write, descriptor ops, subscribe/unsubscribe CCCD
  writes, MTU, RSSI, PHY, priority, reliable-write steps) run one at a time, FIFO, in call order.
- **B-Q-2** Each operation has a timeout (default 10 s; per-call override). On timeout it fails with
  `BleTimeout`; the queue moves on. Android: a late native callback for a timed-out op is dropped.
- **B-Q-3** A failed operation never blocks the queue.
- **B-Q-4** On disconnect, the running and all queued operations fail with `BleDisconnected`, in order.
- **B-Q-5** Transient `BleBusy` (Android `ERROR_GATT_WRITE_REQUEST_BUSY` or a `false` return) is retried
  by the core up to 3 times with short backoff before surfacing.
- **B-Q-6** `writeWithoutResponse` operations also pass through the queue; flow control (§6.3)
  decides when each is released to the OS.

## 6. GATT client

### 6.1 Discovery
- **B-GD-1** `discover()` returns the full database: services, included services, characteristics,
  descriptors. Concurrent calls share one discovery.
- **B-GD-2** Handles from an earlier discovery or an earlier connection throw `BleGattNotFound`.
- **B-GD-3** Services changed (Android 31+ `onServiceChanged`, iOS `didModifyServices`): the core marks
  `gatt` stale, emits `servicesChanged`, fails queued ops that target removed attributes with
  `BleGattNotFound`, and requires `discover()` again (not automatic).

### 6.2 Read / write
- **B-GR-1** `read` returns the full value; long values are read by the OS (Read Blob) — the core
  does not stitch.
- **B-GR-2** iOS: a read result and a notification share one OS callback. While a read is pending on a
  characteristic that is also subscribed, the first value received completes the read **and** is
  delivered to subscribers. Documented; conformance tolerates it.
- **B-GW-1** `write(withResponse)` completes on the OS write confirmation; values longer than
  `maxWriteLength(withResponse)` use the OS long-write procedure where available.
- **B-GW-2** `write(withoutResponse)` value length must be ≤ `maxWriteLength(withoutResponse)`, else
  `BleInvalidArgument`. It completes when the OS accepted the packet (no delivery guarantee).

### 6.3 `writeLarge` and flow control
- **B-WL-1** Splits into chunks of `chunkSize ?? maxWriteLength(type)`; sends in order; reports
  progress after each chunk; stops at the first failure and throws it (bytes sent so far in the error).
- **B-WL-2** withoutResponse pacing: iOS waits for `canSendWriteWithoutResponse`/`peripheralIsReady`;
  Android waits for `onCharacteristicWrite` per packet. No sleeps.
- **B-WL-3** The whole `writeLarge` holds the queue (no interleaving), but checks for cancellation
  between chunks; `disconnect()` aborts it with `BleDisconnected`.

### 6.4 Notifications and indications
- **B-NT-1** `subscribe()` returns a broadcast stream. First listener → CCCD write (queued); the
  stream's first event can only be a value received after the CCCD write succeeded. Later listeners
  share the subscription. Last listener cancels → CCCD disabled (queued, best effort).
- **B-NT-2** `mode: auto` → notify if the characteristic supports it, else indicate. Explicit
  `indicate` when both are supported throws `BleNotSupported` on iOS (OS always picks notify).
- **B-NT-3** Values are delivered in the order received, never dropped by the core. (Back-pressure
  is the app's job; the core buffers.)
- **B-NT-4** On disconnect the stream emits `BleDisconnected` and closes — unless a reconnect policy
  is active, in which case the stream stays open and the subscription is restored after reconnect.
- **B-NT-5** Subscribing to a characteristic without notify/indicate → `BleInvalidArgument`.

### 6.5 Reliable write (Android)
- **B-RW-1** `reliableWrite` begins a transaction, runs `body`, executes on success, aborts on any
  thrown error (the original error is rethrown). iOS/macOS: `BleNotSupported` before `body` runs.

## 7. Link parameters
- **B-MTU-1** `mtu` starts at 23 and updates after negotiation (`mtuChanges`). Android 34+: the OS
  negotiates 517 on the first request and ignores later ones; `requestMtu` still returns the actual
  value. iOS: `mtu = maximumWriteValueLength(withoutResponse) + 3`.
- **B-RS-1** `readRssi` is queued like any GATT operation.
- **B-PR-1** Connection priority and PHY requests are queued; completion means the OS accepted the
  request (Android reports the PHY result; priority has no callback).

## 8. Security
- **B-SE-1** Android `bond()` completes on `BOND_BONDED`, fails with `BleGattError(isSecurity)` on
  `BOND_NONE` after `BONDING`, `BleTimeout` after 60 s. All pairing UI is the OS's.
- **B-SE-2** Operations failing with insufficient authentication/encryption surface as
  `BleGattError(isSecurity: true)`. The core does not retry them automatically.

## 9. Background and restoration (Phase 5)
- **B-BG-1** iOS restoration: native keeps restored peripherals/subscriptions until the Dart side
  attaches, then `restored` replays them once; sessions are re-created as `BleSession`s.
- **B-BG-2** Background scan callbacks run in a background isolate via the registered callback handle;
  if the app is in the foreground they also run there (not on the UI isolate's scan stream).
- **B-BG-3** Android: background connections need the optional foreground service; without it, the OS
  may kill the process and sessions close.

## 10. Peripheral role
- **B-PS-1** `addService` completes after the OS confirms (Android `onServiceAdded`); services are added
  one at a time internally.
- **B-PS-2** Every read/write request with `responseNeeded` must get exactly one `respond`/`fail`.
  If the app does not respond within 25 s the core answers `unlikelyError` and logs a warning; a second
  response throws `StateError`.
- **B-PS-3** Long/prepared writes are assembled by the core (Android) and delivered as one
  `GattWriteRequest`; iOS delivers them whole already.
- **B-PS-4** `notify` waits for OS readiness (Android `onNotificationSent` per central; iOS
  `peripheralManagerIsReady`) — never drops. Values longer than the central's `maxUpdateLength` throw.
- **B-PS-5** iOS rejects unsupported advertise fields, reserved services and descriptor types other than
  0x2901/0x2904 with `BleNotSupported` before calling the OS.
- **B-PS-6** `AdvertisingSet.stop()` is idempotent. Advertising stops when the adapter turns off and
  the set reports it (no automatic restart).

## 11. L2CAP
- **B-L2-1** `openL2cap` completes when the channel is open; `input` delivers bytes in order;
  `write` completes when the OS stream accepted all bytes; closing either side closes `input`.
- **B-L2-2** Channels close with their session (central) or their server (peripheral).

## 12. Errors and logs
- **B-ER-1** Every failure is a `BleException` subtype; native exceptions never leak. Raw platform
  status is kept in `nativeCode`/`rawStatus`.
- **B-ER-2** Unsupported features throw `BleNotSupported` before any native call where the core can
  know (capabilities); otherwise when the native layer reports it.
- **B-LG-1** Logging never changes behaviour or timing beyond formatting cost; below `logLevel`
  records are not created.
