import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/src/model/capabilities.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

PlatformCapabilities _platform({bool flag = true, int? maxConnections}) => PlatformCapabilities(
  osVersion: 'android 34',
  central: flag,
  peripheral: flag,
  requestEnable: flag,
  scan: flag,
  scanModeHonoured: flag,
  scanFilterAddress: flag,
  extendedAdvertisingScan: flag,
  codedPhyScan: flag,
  legacyOnlyScan: flag,
  rawAdvertisementBytes: flag,
  foregroundScanPausesInBackground: flag,
  systemAutoReconnect: flag,
  connectionPriority: flag,
  phy2M: flag,
  phyCoded: flag,
  mtuRequest: flag,
  connectionRssi: flag,
  reliableWrite: flag,
  servicesChangedEvent: flag,
  subscribeModeChoice: flag,
  bond: flag,
  removeBond: flag,
  bondedDeviceList: flag,
  bondStateKnown: flag,
  systemConnectedDevices: flag,
  systemConnectionEvents: flag,
  maxConnections: maxConnections,
);

void main() {
  test('central fields are taken from the platform', () {
    final c = capabilitiesFromPlatform(_platform(maxConnections: 7));
    expect(c.central, isTrue);
    expect(c.reliableWrite, isTrue);
    expect(c.systemConnectionEvents, isTrue);
    expect(c.maxConnections, 7);
  });

  test('false and null are kept', () {
    final c = capabilitiesFromPlatform(_platform(flag: false));
    expect(c.central, isFalse);
    expect(c.mtuRequest, isFalse);
    expect(c.maxConnections, isNull);
  });

  test('fields the bridge does not report yet default to unsupported', () {
    final c = capabilitiesFromPlatform(_platform());
    // Background, L2CAP, accessory and peripheral-role details arrive with T-201b/c.
    expect(c.peripheral, isFalse);
    expect(c.backgroundScan, isFalse);
    expect(c.backgroundScanRequiresServiceFilter, isFalse);
    expect(c.l2capClient, isFalse);
    expect(c.l2capServer, isFalse);
    expect(c.stateRestoration, isFalse);
    expect(c.foregroundService, isFalse);
    expect(c.accessoryPicker, isFalse);
    expect(c.gattServer, isFalse);
    expect(c.advertising, isFalse);
    expect(c.maxAdvertisingSets, isNull);
    expect(c.maxLegacyAdvertisingPayloadBytes, 0);
    expect(c.serverDescriptorTypes, isNull);
  });
}
