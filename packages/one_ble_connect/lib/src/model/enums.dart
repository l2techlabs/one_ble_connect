// Closed enums of the public API (api.md §2–§9). Members are fixed at 1.0 (D-17).

/// Radio state.
enum AdapterState {
  /// Not known yet (also iOS "resetting").
  unknown,

  /// No Bluetooth LE on this device.
  unsupported,

  /// The app may not use Bluetooth.
  unauthorized,

  /// Bluetooth is off.
  poweredOff,

  /// Turning on.
  turningOn,

  /// On and usable.
  poweredOn,

  /// Turning off.
  turningOff,
}

/// Role an app uses Bluetooth in.
enum BleRole {
  /// Scans and connects to devices.
  central,

  /// Acts as a device (GATT server, advertising).
  peripheral,
}

/// Overall result of `prepare()`.
enum BleReadiness {
  /// Everything is in place.
  ready,

  /// A permission was denied.
  permissionDenied,

  /// A permission was denied permanently.
  permissionPermanentlyDenied,

  /// Bluetooth is off.
  poweredOff,

  /// Android 24–30: location services are off, so scans return nothing.
  locationServicesOff,

  /// No Bluetooth LE.
  unsupported,

  /// Missing manifest entry / Info.plist key / app target SDK < 31.
  misconfigured,
}

/// State of one permission.
enum BlePermissionState {
  /// Granted.
  granted,

  /// Denied, can be asked again.
  denied,

  /// Denied, only the settings page can change it.
  permanentlyDenied,

  /// Not needed on this OS version.
  notRequired,

  /// Restricted by policy (iOS).
  restricted,

  /// Not asked yet.
  notDetermined,
}

/// Settings page for `openSettings`.
enum BleSettingsPage {
  /// Bluetooth settings.
  bluetooth,

  /// This app's settings.
  app,

  /// Location settings (Android).
  location,
}

/// Scan duty cycle (a hint, H-1).
enum ScanMode {
  /// Least power.
  lowPower,

  /// Default.
  balanced,

  /// Fastest discovery.
  lowLatency,

  /// Only results other apps' scans produce (Android).
  opportunistic,
}

/// PHY to scan on.
enum ScanPhy {
  /// All supported PHYs.
  all,

  /// LE 1M only.
  le1M,

  /// LE Coded only.
  leCoded,
}

/// What the Android scan throttle guard does when the budget is used up.
enum ThrottleAction {
  /// Delay the start until allowed.
  wait,

  /// Fail with `BleScanThrottled`.
  fail,
}

/// PHY an advertisement was received on.
enum AdvertisementPhy {
  /// Not reported.
  unknown,

  /// No secondary PHY (legacy advertising).
  none,

  /// LE 1M.
  le1M,

  /// LE 2M.
  le2M,

  /// LE Coded.
  leCoded,
}

/// Lifecycle of a session.
enum SessionState {
  /// Connecting.
  connecting,

  /// Connected and usable.
  connected,

  /// Reconnecting under a reconnect policy.
  reconnecting,

  /// Disconnecting.
  disconnecting,

  /// Closed (terminal).
  closed,
}

/// GATT write type.
enum WriteType {
  /// Acknowledged by the remote device.
  withResponse,

  /// Not acknowledged.
  withoutResponse,
}

/// How to subscribe to a characteristic.
enum SubscribeMode {
  /// Notify if supported, else indicate.
  auto,

  /// Notifications.
  notify,

  /// Indications.
  indicate,
}

/// Android connection priority (a hint on Android, H-4).
enum ConnectionPriority {
  /// Default.
  balanced,

  /// Low latency, more power.
  high,

  /// Less power, more latency.
  lowPower,
}

/// LE PHY.
enum BlePhy {
  /// Not reported (output only; as input it is invalid).
  unknown,

  /// LE 1M.
  le1M,

  /// LE 2M.
  le2M,

  /// LE Coded.
  leCoded,
}

/// LE Coded PHY coding.
enum CodedPhyOption {
  /// No preference.
  noPreference,

  /// S=2.
  s2,

  /// S=8.
  s8,
}

/// Bond (pairing) state of a device.
enum BondState {
  /// The platform cannot tell (iOS).
  unknown,

  /// Not bonded.
  none,

  /// Bonding in progress.
  bonding,

  /// Bonded.
  bonded,
}

/// State of the local GATT server.
enum PeripheralServerState {
  /// Not known.
  unknown,

  /// Running.
  active,

  /// Reset by the OS or the adapter turning off; services must be added again.
  reset,
}

/// Advertising interval.
enum AdvertiseInterval {
  /// Least frequent.
  low,

  /// Default.
  balanced,

  /// Most frequent.
  high,
}

/// Advertising transmit power.
enum AdvertiseTxPower {
  /// Lowest.
  ultraLow,

  /// Low.
  low,

  /// Medium.
  medium,

  /// High.
  high,
}

/// Why an advertising set stopped.
enum AdvertiseStopReason {
  /// Not reported.
  unknown,

  /// Stopped by the app.
  stopped,

  /// Its timeout elapsed.
  timeout,

  /// Bluetooth turned off.
  adapterOff,

  /// The OS reset advertising.
  osReset,
}

/// Log level.
enum BleLogLevel {
  /// Everything.
  trace,

  /// Debugging detail.
  debug,

  /// Normal events.
  info,

  /// Problems that were handled.
  warning,

  /// Failures.
  error,

  /// Nothing.
  off,
}
