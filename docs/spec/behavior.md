# one_ble_connect — Behaviour contract

Status: **approved at G1 (2026-12-10)** · Task: T-103 · Companion to `api.md`.

Every rule holds on every platform unless a platform note says otherwise. Each rule has an id
(`B-…`) for conformance scenarios and tests. Tags: **[fake]** checkable against the fake backend
(with fake time), **[device]** needs real hardware or the test bench, **[manual]** human check.
"Core" = pure-Dart core layer; "native" = Kotlin/Swift layer.

---

## 1. Lifecycle and threading

- **B-LC-1** [device] Futures complete and stream events arrive on the calling isolate, in the order
  the native side produced them. Native code marshals every OS callback onto one serial queue per
  manager before sending it to Dart.
- **B-LC-2** [manual] Native managers are created on the first call that needs them. Exception (iOS):
  after `BleBackground.enableRestoration()`, managers are created with restore ids at plugin
  registration on every later launch. `checkPermissions()` and listening to `states` never create a
  manager; before one exists, `states` reports `unknown` / `unauthorized` from the class-level
  authorization.
- **B-LC-3** [manual] Hot restart or engine detach: native closes every connection, scan,
  advertising set, GATT server, L2CAP channel and pending connect it opened for that engine.
  Restored state (§9) is the only thing a new Dart side inherits.
- **B-LC-4** [fake] Capabilities are computed once and recomputed each time the adapter reaches
  `poweredOn`.

## 2. Adapter and permissions

- **B-AD-1** [fake] `states` emits the current state first to each listener, then every change,
  de-duplicated. iOS `resetting` maps to `unknown`.
- **B-AD-2** [fake] An operation that needs the radio, called while the state is `unknown`, waits up to
  2 s for a definite state. Then, if not `poweredOn`, it fails with `BlePoweredOff`, or
  `BlePermissionDenied` when `unauthorized`.
- **B-AD-3** [fake] When the adapter leaves `poweredOn`:
  scans emit `BlePoweredOff` and close; sessions with `ReconnectPolicy.none` go to `closed`;
  `backoff` and `system` sessions go to `reconnecting` and resume attempts once `poweredOn` returns;
  `systemConnectionEvents` streams emit `BlePoweredOff` and close (the core sends the native stop
  best-effort, without waiting for it); advertising sets complete `stopped` with `adapterOff`; `serverStates` emits `reset` and all added
  services are cleared (the app re-adds them after `active`);
  L2CAP channels close.
- **B-AD-4** [fake] `prepare()` returns a `BleReadiness` and never throws for expected states.
  Misconfiguration (missing `NSBluetoothAlwaysUsageDescription`, a missing manifest permission, app
  target SDK < 31) returns `misconfigured` from `prepare()` and makes every other entry point throw
  `BleMisconfigured`. The check runs before any OS call, so iOS never terminates the app.
- **B-AD-5** [manual] iOS `requestPermissions` creates the manager and completes when authorization
  leaves `notDetermined`.
- **B-AD-6** [fake] Android API 24–30: `prepare()` returns `locationServicesOff` when location services
  are off, and `scan()` fails with `BlePermissionDenied(permissions: ['LOCATION_SERVICES'])` (documented
  pseudo-permission name). The same applies on Android 31+ when `scanForLocation` is true.

## 3. Scanning

- **B-SC-1** [fake] One scan per app. Listening to a second `scan()` while one runs emits
  `BleScanInProgress` as its only event and closes. Cancelling a scan's subscription stops it; a
  later `scan()` starts only after the stop completed.
- **B-SC-2** [fake] The stream is single-subscription and closes normally at `timeout`.
- **B-SC-3** [fake] OR across filters, AND within one. Conditions the platform cannot apply natively
  are applied in the core; results are the same either way. No filters = all devices.
- **B-SC-4** [fake] `allowDuplicates: false` emits a device once, then again only when its
  advertisement data changes or `duplicateWindow` (if set) has passed since it was last emitted.
  `true` emits every report. [device] iOS in the background coalesces duplicates itself.
- **B-SC-5** [fake] Android throttle guard: the core counts scan starts in a sliding `window`. Over
  `maxStarts`: `wait` delays the native start until allowed (the stream stays open, empty);
  `fail` emits `BleScanThrottled(retryAfter)` and closes. Native
  `SCAN_FAILED_SCANNING_TOO_FREQUENTLY` maps to `BleScanThrottled` too.
- **B-SC-6** [fake] A native scan failure is one error event, then close.
- **B-SC-7** [device] iOS: a foreground scan without a service filter stops delivering results while
  the app is in the background (`capabilities.foregroundScanPausesInBackground`). The stream stays
  open, logs a warning when the app is backgrounded, and resumes delivery in the foreground.
- **B-SC-8** [fake] A non-default option the platform cannot honour (`legacyOnly`, `phy`, `address`
  filter) fails `scan()` with `BleNotSupported` before scanning. `mode` is a hint (H-1).

## 4. Connections and sessions

- **B-CN-1** [fake] `connect(id)` with an open session for `id` returns that session; its options are
  kept and the new options are ignored (logged). Concurrent `connect(id)` calls share one attempt;
  the first call's options win.
- **B-CN-2** [fake] By default `connect` completes after the link is up, the MTU request finished,
  and discovery finished. An MTU failure is logged and not fatal; a discovery failure (link still up) fails `connect`
  with the discovery error and closes the link. A link drop during MTU or discovery is B-CN-3
  (`BleConnectionFailed`), not a discovery error.
- **B-CN-3** [fake] The initial attempt always uses `ConnectOptions.timeout`, whatever the reconnect
  policy (Android first attempt uses a direct connect). On timeout the core cancels the native
  attempt and throws `BleTimeout(connect)`. Time in the OS connection queue counts. Any link drop
  before `connect()` completes (including during MTU or discovery) throws `BleConnectionFailed`
  with `nativeCode`.
- **B-CN-4** [fake] `cancelConnect(id)` makes the pending `connect(id)` throw `BleCancelled` and
  cancels the native attempt. During `reconnecting`, use `disconnect()` instead.
- **B-CN-5** [fake] States: `connecting → connected → disconnecting → closed`, and
  `connected → reconnecting → connected | closed`. `closed` is terminal; `states` completes after
  emitting it.
- **B-CN-6** [fake] Unexpected disconnect: `none` → `closed`. `backoff` → `reconnecting`; attempts
  after `initialDelay × factor^n` (capped at `maxDelay`, ±20 % jitter), each with the connect timeout;
  on success MTU + rediscovery run, handles re-resolve (api.md §4.1), subscriptions are restored, then
  `connected`; after `maxAttempts` failures → `closed`. `system` → the OS keeps a pending connection
  with no timeout.
- **B-CN-7** [fake] Operations called while `reconnecting` are queued and run after reconnection;
  they fail with `BleDisconnected` if the session closes first. Their timeouts start when they run.
- **B-CN-8** [fake] `disconnect()` is idempotent, cancels reconnect attempts, and always ends in
  `closed`.
- **B-CN-9** [device] Android: every `BluetoothGatt` is `close()`d exactly once.
- **B-CN-10** [fake] Sessions are independent: one session's failure never affects another's queue.
- **B-CN-11** [fake] `systemConnectionEvents` has one filter at a time (approved by the maintainer
  2026-12-10). Calls with the same filter (the same set of services and the same set of ids) share
  one native registration: the first listen starts it, the last cancel stops it. A call with another
  filter while one is active emits `BleInvalidState`, then closes, without a native call. A call
  with neither services nor ids emits `BleInvalidArgument`, then closes, without a native call.

## 5. Operation queue (per session)

- **B-Q-1** [fake] GATT operations (read, write, descriptor ops, CCCD writes, MTU, RSSI, PHY, priority,
  reliable-write steps, bond) run one at a time, FIFO in call order.
- **B-Q-2** [fake] Each GATT operation has a timeout (`ConnectOptions.operationTimeout`, per-call
  override). For `writeLarge` and `reliableWrite` the timeout applies to each chunk / step, not the
  whole. **On a GATT operation timeout the session disconnects**: the timed-out op fails with
  `BleTimeout`, queued ops with `BleDisconnected`, then the reconnect policy applies. Reason: neither
  Android (one outstanding GATT op, late callbacks) nor iOS (callbacks carry no request id) can safely
  start the next op while the late one may still complete. **Exceptions** — these fail only the call
  with `BleTimeout` and keep the session: `requestMtu` (also non-fatal inside `connect`, D-23) and
  `bond` (no GATT callback is pending). [D-20]
- **B-Q-3** [fake] An operation that fails (not by timeout) never blocks the queue.
- **B-Q-4** [fake] On disconnect the running and all queued operations fail with `BleDisconnected`,
  in order.
- **B-Q-5** [fake] Transient busy (Android `ERROR_GATT_WRITE_REQUEST_BUSY` or a `false` return) is
  retried up to 3 times (10, 50, 200 ms) before failing with `BleBusy`.
- **B-Q-6** [fake] `reliableWrite` and `writeLarge` hold the queue for their whole duration.

## 6. GATT client

### 6.1 Discovery
- **B-GD-1** [fake] `discover()` returns every attribute the OS exposes to apps. Concurrent calls
  share one discovery.
- **B-GD-2** [fake] Handles are logical and re-resolved after each discovery; a handle whose attribute
  is gone, or used after `closed`, throws `BleGattNotFound`.
- **B-GD-3** [fake] On services changed (Android 31+, iOS `didModifyServices`) the core marks `gatt`
  stale, emits `servicesChanged`, and fails queued ops on removed attributes with `BleGattNotFound`.
  The app calls `discover()` again (not automatic).

### 6.2 Read / write
- **B-GR-1** [device] `read` returns the full value; long values are read by the OS.
- **B-GR-2** [device] iOS: a read and a notification share one OS callback. While a read is pending on
  a subscribed characteristic, the first value received completes the read **and** goes to
  subscribers. Conformance tolerates this. [D-24]
- **B-GW-1** [fake] `write(withResponse)` completes on the OS confirmation; values longer than
  `maxWriteLength(withResponse)` use the OS long-write procedure.
- **B-GW-2** [fake] `write(withoutResponse)` longer than `maxWriteLength(withoutResponse)` throws
  `BleInvalidArgument`. It completes when the OS accepted the packet.

### 6.3 `writeLarge`
- **B-WL-1** [fake] Chunks of `chunkSize ?? maxWriteLength(type)`, in order, `onProgress` after each
  chunk. On failure or cancellation (checked between chunks) throws
  `BleWriteIncomplete(bytesSent, cause)`, with `cause` `BleCancelled` for cancellation. A
  `BleCancellation` already cancelled before the call throws `BleCancelled` with no native call.
- **B-WL-2** [device] `withoutResponse` pacing uses OS flow control (iOS `canSendWriteWithoutResponse`
  / `peripheralIsReady`; Android `onCharacteristicWrite` per packet). No sleeps.

### 6.4 Subscriptions
- **B-NT-1** [fake] `subscribe()` completes after the CCCD write succeeded; only values received after
  that reach `values`. A second `subscribe()` to the same characteristic shares the CCCD; the CCCD is
  disabled (queued, best effort) when the last `BleSubscription` is cancelled.
- **B-NT-2** [fake] `auto` → notify if supported, else indicate. A second `subscribe()` with a mode
  different from the active one throws `BleInvalidArgument`. Explicit `indicate` on a characteristic
  that also supports notify throws `BleNotSupported` on iOS.
- **B-NT-3** [fake] Values arrive in the order received; the core never drops or reorders them.
  The stream buffers while paused (Dart stream semantics).
- **B-NT-4** [fake] On disconnect `values` emits `BleDisconnected` and closes, unless the reconnect
  policy restores the subscription (then it stays open).
- **B-NT-5** [fake] Subscribing to a characteristic without notify/indicate throws `BleInvalidArgument`.

### 6.5 Reliable write (Android)
- **B-RW-1** [fake] Begin, run `body`, execute on success, abort on any thrown error (rethrown).
  Calls on the session other than `tx` inside `body` throw `BleInvalidState`. Elsewhere:
  `BleNotSupported` before `body` runs.

## 7. Link parameters
- **B-MTU-1** [fake] `mtu` starts at 23 and changes only through `mtuChanges`. `requestMtu` returns the
  negotiated value. [device] Android 34+ negotiates 517 once and ignores later requests. iOS:
  `mtu = maximumWriteValueLength(withoutResponse) + 3`; `requestMtu` returns it without a request.
- **B-RS-1** [fake] `readRssi` is queued like any GATT op.
- **B-PR-1** [fake] PHY and priority requests are queued; completion = the OS accepted the request.

## 8. Security
- **B-SE-1** [fake] Android `bond()` completes on bonded; fails with `BleGattError(isSecurity: true)`
  (status `insufficientAuthentication`, documented) when bonding falls back to none; `BleTimeout(bond)` after its timeout. Pairing UI is the OS's.
- **B-SE-2** [fake] Insufficient authentication/encryption errors surface as
  `BleGattError(isSecurity: true)`; the core does not retry them.

## 9. Background and restoration (Phase 5)
- **B-BG-1** [device] iOS restoration: native holds restored peripherals and subscriptions until Dart
  attaches; `restored` replays them once on the main isolate as `BleSession`s / `BleSubscription`s.
- **B-BG-2** [device] Background scan results are delivered only to the registered
  `BackgroundScanCallback`, run in a background isolate — also when the app is in the foreground.
  They never appear on a `scan()` stream.
- **B-BG-4** [fake] iOS `BleBackground.startScan` with a filter that has no service UUID throws
  `BleInvalidArgument` before any native call. `startForegroundService`/`stopForegroundService` on
  iOS throw `BleNotSupported`.
- **B-BG-3** [device] Android: background connections stay up only while the plugin's foreground
  service (or the app's own) runs.

## 10. Peripheral role
- **B-PS-1** [fake] `addService` completes after the OS confirms; services are added one at a time.
- **B-PS-2** [fake] `readRequests`/`writeRequests` are single-subscription. With no listener, requests
  are answered `requestNotSupported`. Each request needing a response gets exactly one
  `respond`/`fail`; a second throws `BleInvalidState`. No answer within 25 s → the core answers
  `unlikelyError` and logs a warning.
- **B-PS-3** [fake] Read offsets (long reads) are served by the core from the full value given to
  `respond`. Prepared/long writes are assembled by the core (Android) and delivered whole.
- **B-PS-4** [fake] iOS write batches: one `GattWriteRequest` per attribute with a shared `batch`; the
  OS gets one answer — the first `fail` status, else success — after all are answered.
- **B-PS-5** [fake] `notify` waits for OS readiness per central (Android `onNotificationSent`, iOS
  `peripheralManagerIsReady`); it never drops a value. A value longer than a target's
  `maxUpdateLength` throws `BleInvalidArgument`.
- **B-PS-6** [fake] Before calling the OS, iOS rejects with `BleNotSupported`: advertise fields other
  than local name and service UUIDs, any non-null `AdvertiseOptions` field it cannot honour, a scan
  response, a second advertising set, reserved services, and descriptors other than 0x2901/0x2904.
  `AdvertiseOptions.timeout` is honoured on iOS by a core timer (stop → `stopped(timeout)`).
- **B-PS-7** [fake] `AdvertisingSet.stop()` is idempotent; `stopped` completes exactly once with the
  reason. No automatic restart.

## 11. L2CAP
- **B-L2-1** [device] `openL2cap` completes when open; `input` delivers bytes in order; `write`
  completes when the OS accepted all bytes; either side closing closes `input`.
- **B-L2-2** [fake] Channels close with their session (central) or server (peripheral).

## 12. Errors and logs
- **B-ER-1** [fake] Every failure is a `BleException`; native exceptions never leak. The raw platform
  status, when any, is in `nativeCode`.
- **B-ER-2** [fake] Unsupported features fail with `BleNotSupported` before any native call when the
  core can know from capabilities; otherwise when native reports it.
- **B-LG-1** [fake] With `logLevel = off`, `logs` emits nothing. Raising the level emits records at
  and above it only.
