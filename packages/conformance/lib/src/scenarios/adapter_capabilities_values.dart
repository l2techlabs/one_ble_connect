import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// The api.md §2.1 fields the bridge carries today (T-201a), by name.
// TODO(T-201b, T-201c): add the peripheral-role, L2CAP, background and accessory fields as they
// reach the bridge; until then the core reports them false/null on every platform.
final Map<String, Object? Function(BleCapabilities)> _bridged = {
  'central': (c) => c.central,
  'requestEnable': (c) => c.requestEnable,
  'scan': (c) => c.scan,
  'scanModeHonoured': (c) => c.scanModeHonoured,
  'scanFilterAddress': (c) => c.scanFilterAddress,
  'extendedAdvertisingScan': (c) => c.extendedAdvertisingScan,
  'codedPhyScan': (c) => c.codedPhyScan,
  'legacyOnlyScan': (c) => c.legacyOnlyScan,
  'rawAdvertisementBytes': (c) => c.rawAdvertisementBytes,
  'foregroundScanPausesInBackground': (c) => c.foregroundScanPausesInBackground,
  'maxConnections': (c) => c.maxConnections,
  'systemAutoReconnect': (c) => c.systemAutoReconnect,
  'connectionPriority': (c) => c.connectionPriority,
  'phy2M': (c) => c.phy2M,
  'phyCoded': (c) => c.phyCoded,
  'mtuRequest': (c) => c.mtuRequest,
  'connectionRssi': (c) => c.connectionRssi,
  'reliableWrite': (c) => c.reliableWrite,
  'servicesChangedEvent': (c) => c.servicesChangedEvent,
  'subscribeModeChoice': (c) => c.subscribeModeChoice,
  'bond': (c) => c.bond,
  'removeBond': (c) => c.removeBond,
  'bondedDeviceList': (c) => c.bondedDeviceList,
  'bondStateKnown': (c) => c.bondStateKnown,
  'systemConnectedDevices': (c) => c.systemConnectedDevices,
  'systemConnectionEvents': (c) => c.systemConnectionEvents,
};

/// adapter.capabilities.values — every reported capability equals the expected record for the
/// target (F: the profile, for every shipped profile; B-LC-4).
final Scenario adapterCapabilitiesValues = Scenario(
  id: 'adapter.capabilities.values',
  rules: const ['B-LC-4'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    // E/P compare against the bench config record, which arrives with T-303 / T-304.
    final fake = ctx.fake;
    if (fake == null) fail('no expected capability record for ${ctx.target.name} yet');
    final profiles = [
      FakeProfile.android24,
      FakeProfile.android30,
      FakeProfile.android31,
      FakeProfile.android33,
      FakeProfile.android34,
      FakeProfile.android36,
      FakeProfile.ios13,
      FakeProfile.ios17,
      FakeProfile.ios18,
    ];
    for (final profile in profiles) {
      // A new profile is reported from the next poweredOn on (B-LC-4).
      fake
        ..profile = profile
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOn;
      await Future<void>.delayed(Duration.zero);
      final caps = await BleAdapter.instance.capabilities();
      _bridged.forEach((name, read) {
        expect(read(caps), profile.capability(name), reason: '${profile.osVersion} $name');
      });
    }
  },
);
