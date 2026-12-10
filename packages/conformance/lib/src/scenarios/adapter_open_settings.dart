import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import '../scenario.dart';

/// adapter.openSettings — F: each `BleSettingsPage` reaches the fake with that page, no error.
/// On a device each page opens the matching system screen (M).
final Scenario adapterOpenSettings = Scenario(
  id: 'adapter.openSettings',
  rules: const [],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    List<Object?> sent() => fake.calls.singleWhere((c) => c.operation == 'openSettings').arguments;
    for (final page in BleSettingsPage.values) {
      fake.clearCalls();
      await BleAdapter.instance.openSettings(page: page);
      expect(sent(), [PlatformSettingsPage.values.byName(page.name)], reason: page.name);
    }
    fake.clearCalls();
    await BleAdapter.instance.openSettings();
    expect(sent(), [PlatformSettingsPage.bluetooth], reason: 'default page');
  },
);
