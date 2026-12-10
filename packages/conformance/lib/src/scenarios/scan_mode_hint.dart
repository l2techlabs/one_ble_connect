import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.mode.hint — every `ScanMode` is accepted on both profiles and the scan runs: the mode is a
/// hint (H-1, B-SC-8), never an error. Android honours it (`scanModeHonoured` true; the mode reaches
/// the OS), iOS chooses its own duty cycle (`scanModeHonoured` false). F only.
final Scenario scanModeHint = Scenario(
  id: 'scan.mode.hint',
  rules: const ['B-SC-8'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    Future<void> check({required bool honoured}) async {
      expect((await BleAdapter.instance.capabilities()).scanModeHonoured, honoured);
      for (final mode in ScanMode.values) {
        fake.clearCalls();
        final found = await scanFor(options: ScanOptions(mode: mode));
        expect(found.where(isPeer), isNotEmpty, reason: '$mode: the scan runs');
        final settings = nativeStarts(fake).single.arguments[2]! as PlatformScanSettings;
        expect(settings.mode.name, mode.name, reason: '$mode is passed to the OS');
      }
    }

    await check(honoured: true);
    await switchProfile(fake, FakeProfile.ios18);
    await check(honoured: false);
  },
);
