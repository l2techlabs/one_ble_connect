import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';

/// adapter.requestEnable — Android: system dialog, `true` if on afterwards; iOS → `BleNotSupported`
/// (B-ER-2). F runs both: the iOS profile, then the Android profile with the dialog accepted and
/// refused. On P only the `BleNotSupported` branch is automated; where the device reports
/// `requestEnable`, the dialog is M and P asserts nothing.
final Scenario adapterRequestEnable = Scenario(
  id: 'adapter.requestEnable',
  rules: const ['B-ER-2'],
  targets: const {TargetKind.f, TargetKind.p},
  run: (ctx) async {
    final adapter = BleAdapter.instance;
    final fake = ctx.fake;
    if (fake == null) {
      // A phone that can show the dialog (Android): the dialog is a manual check (M).
      if ((await adapter.capabilities()).requestEnable) return;
      await expectLater(adapter.requestEnable(), throwsA(isA<BleNotSupported>()));
      return;
    }

    fake.profile = FakeProfile.ios18;
    await expectLater(adapter.requestEnable(), throwsA(isA<BleNotSupported>()));
    expect(fake.calls.map((c) => c.operation), isNot(contains('requestEnable')));

    // Android: the new profile is reported from the next poweredOn on.
    fake
      ..profile = FakeProfile.android34
      ..nativeAdapterState = AdapterState.poweredOff
      ..nativeAdapterState = AdapterState.poweredOn
      ..nativeAdapterState = AdapterState.poweredOff;
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.requestEnable(), isTrue, reason: 'dialog accepted');
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.state, AdapterState.poweredOn);
    expect(await adapter.requestEnable(), isTrue, reason: 'already on');

    fake
      ..enableRequestAccepted = false
      ..nativeAdapterState = AdapterState.poweredOff;
    await Future<void>.delayed(Duration.zero);
    expect(await adapter.requestEnable(), isFalse, reason: 'dialog refused');
    expect(await adapter.state, AdapterState.poweredOff);
  },
);
