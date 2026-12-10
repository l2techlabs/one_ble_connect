import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'identifiers.dart';

/// What this device and OS can do (api.md §2.1). `null` int fields mean "the platform does not say".
final class BleCapabilities {
  const BleCapabilities._({
    this.central = false,
    this.peripheral = false,
    this.requestEnable = false,
    this.scan = false,
    this.scanModeHonoured = false,
    this.scanFilterAddress = false,
    this.extendedAdvertisingScan = false,
    this.codedPhyScan = false,
    this.legacyOnlyScan = false,
    this.rawAdvertisementBytes = false,
    this.foregroundScanPausesInBackground = false,
    this.maxConnections,
    this.systemAutoReconnect = false,
    this.connectionPriority = false,
    this.phy2M = false,
    this.phyCoded = false,
    this.mtuRequest = false,
    this.connectionRssi = false,
    this.reliableWrite = false,
    this.servicesChangedEvent = false,
    this.subscribeModeChoice = false,
    this.bond = false,
    this.removeBond = false,
    this.bondedDeviceList = false,
    this.bondStateKnown = false,
    this.systemConnectedDevices = false,
    this.systemConnectionEvents = false,
  });

  /// Central role available.
  final bool central;

  /// Peripheral role available.
  final bool peripheral;

  /// `requestEnable()` shows a system dialog.
  final bool requestEnable;

  /// Free scanning (false on Web: use the device picker).
  final bool scan;

  /// `ScanOptions.mode` is honoured.
  final bool scanModeHonoured;

  /// `ScanFilter.address` works.
  final bool scanFilterAddress;

  /// Extended advertisements are received.
  final bool extendedAdvertisingScan;

  /// Scanning on LE Coded is possible.
  final bool codedPhyScan;

  /// `ScanOptions.legacyOnly` can be honoured; also gates `ScanOptions.phy` `le1M` (the same
  /// Android 26+ API; iOS cannot choose a PHY).
  final bool legacyOnlyScan;

  /// `Advertisement.rawBytes` is available.
  final bool rawAdvertisementBytes;

  /// Background scanning is possible.
  final bool backgroundScan = false;

  /// Background scans need a service UUID in every filter.
  final bool backgroundScanRequiresServiceFilter = false;

  /// A foreground scan without service filter pauses while the app is in the background.
  final bool foregroundScanPausesInBackground;

  /// Simultaneous connections, if the platform says.
  final int? maxConnections;

  /// OS-level auto-reconnect is available.
  final bool systemAutoReconnect;

  /// `requestConnectionPriority` is available.
  final bool connectionPriority;

  /// LE 2M PHY.
  final bool phy2M;

  /// LE Coded PHY.
  final bool phyCoded;

  /// `requestMtu` actually requests (false: it returns the current MTU).
  final bool mtuRequest;

  /// `readRssi` on a connection.
  final bool connectionRssi;

  /// `reliableWrite`.
  final bool reliableWrite;

  /// `servicesChanged` events.
  final bool servicesChangedEvent;

  /// Explicit notify/indicate choice when both are supported.
  final bool subscribeModeChoice;

  /// `bond()`.
  final bool bond;

  /// `removeBond()`.
  final bool removeBond;

  /// `bondedDevices()`.
  final bool bondedDeviceList;

  /// `bondState` is known (else `unknown`).
  final bool bondStateKnown;

  /// L2CAP client channels.
  final bool l2capClient = false;

  /// L2CAP server (publish).
  final bool l2capServer = false;

  /// `systemConnectedDevices`.
  final bool systemConnectedDevices;

  /// `systemConnectionEvents`.
  final bool systemConnectionEvents;

  /// iOS state restoration.
  final bool stateRestoration = false;

  /// Android foreground service.
  final bool foregroundService = false;

  /// System device picker.
  final bool accessoryPicker = false;

  /// GATT server.
  final bool gattServer = false;

  /// Descriptor types a GATT server may create; null = any.
  final Set<BleUuid>? serverDescriptorTypes = null;

  /// Central connect/disconnect events in the peripheral role.
  final bool centralConnectionEvents = false;

  /// `notify(confirm: true)`.
  final bool indicationConfirmation = false;

  /// Advertising.
  final bool advertising = false;

  /// Manufacturer data in advertisements.
  final bool advertiseManufacturerData = false;

  /// Service data in advertisements.
  final bool advertiseServiceData = false;

  /// Custom scan response.
  final bool advertiseScanResponse = false;

  /// `AdvertiseOptions.connectable` can be chosen.
  final bool advertiseConnectableChoice = false;

  /// `AdvertiseOptions.discoverable` can be chosen.
  final bool advertiseDiscoverableChoice = false;

  /// `AdvertiseOptions.interval` can be chosen.
  final bool advertiseIntervalChoice = false;

  /// `AdvertiseOptions.txPower` can be chosen.
  final bool advertiseTxPowerChoice = false;

  /// Extended advertising.
  final bool extendedAdvertising = false;

  /// Periodic advertising.
  final bool periodicAdvertising = false;

  /// Concurrent advertising sets, if the platform says.
  final int? maxAdvertisingSets = null;

  /// Legacy advertising payload bytes (excluding AD headers).
  final int maxLegacyAdvertisingPayloadBytes = 0;

  /// Local-name bytes the OS puts in the scan response, if it says.
  final int? maxScanResponseNameBytes = null;

  /// Extended advertising data bytes, if the platform says.
  final int? maxExtendedAdvertisingDataBytes = null;
}

/// Internal: builds [BleCapabilities] from the bridge. Fields the bridge does not report yet
/// (peripheral role, L2CAP, background, accessory; T-201b/c) stay unsupported.
BleCapabilities capabilitiesFromPlatform(PlatformCapabilities p) {
  final c = _fromPlatform(p);
  _platforms[c] = p.osVersion.trim().toLowerCase().split(RegExp(r'\s+')).first;
  return c;
}

final Expando<String> _platforms = Expando('platform');

/// Internal: the platform word of the bridge's `osVersion` ("android", "ios") these capabilities
/// came from, for platform-specific core behaviour (the Android scan throttle guard, the iOS
/// empty-`withServices` check of `systemConnectedDevices`):
/// trimmed, lower case, up to the first whitespace ("Android 34" → "android", "android-34" →
/// "android-34"). Not part of the public API; empty for capabilities not built from the bridge.
@internal
String platformOf(BleCapabilities c) => _platforms[c] ?? '';

BleCapabilities _fromPlatform(PlatformCapabilities p) => BleCapabilities._(
  central: p.central,
  // The peripheral role is reported once its features are on the bridge (T-201b).
  peripheral: false,
  requestEnable: p.requestEnable,
  scan: p.scan,
  scanModeHonoured: p.scanModeHonoured,
  scanFilterAddress: p.scanFilterAddress,
  extendedAdvertisingScan: p.extendedAdvertisingScan,
  codedPhyScan: p.codedPhyScan,
  legacyOnlyScan: p.legacyOnlyScan,
  rawAdvertisementBytes: p.rawAdvertisementBytes,
  foregroundScanPausesInBackground: p.foregroundScanPausesInBackground,
  maxConnections: p.maxConnections,
  systemAutoReconnect: p.systemAutoReconnect,
  connectionPriority: p.connectionPriority,
  phy2M: p.phy2M,
  phyCoded: p.phyCoded,
  mtuRequest: p.mtuRequest,
  connectionRssi: p.connectionRssi,
  reliableWrite: p.reliableWrite,
  servicesChangedEvent: p.servicesChangedEvent,
  subscribeModeChoice: p.subscribeModeChoice,
  bond: p.bond,
  removeBond: p.removeBond,
  bondedDeviceList: p.bondedDeviceList,
  bondStateKnown: p.bondStateKnown,
  systemConnectedDevices: p.systemConnectedDevices,
  systemConnectionEvents: p.systemConnectionEvents,
);
