import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.filter.address — where `scanFilterAddress` (Android): only the device on that public
/// address; elsewhere (iOS) `scan()` fails with `BleNotSupported` before scanning (B-SC-8, B-ER-2,
/// D-6). F runs both branches: the Android profile first, then the iOS one.
final Scenario scanFilterAddress = Scenario(
  id: 'scan.filter.address',
  rules: const ['B-SC-8'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    addDecoys(ctx);
    const filters = [ScanFilter(address: peerAddress)];
    Future<void> check() async {
      if ((await BleAdapter.instance.capabilities()).scanFilterAddress) {
        expectFound(
          ctx,
          await scanFor(filters: filters),
          isPeer,
          onF: {fakePeer},
          reason: 'address',
        );
      } else {
        ctx.fake?.clearCalls();
        await expectLater(
          BleCentral.instance.scan(filters: filters, timeout: scanWindow),
          emitsInOrder(<Object>[emitsError(isA<BleNotSupported>()), emitsDone]),
        );
        if (ctx.fake case final fake?) {
          expect(fake.calls.map((c) => c.operation), isNot(contains('startScan')));
        }
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      expect((await BleAdapter.instance.capabilities()).scanFilterAddress, isTrue);
      // The iOS branch: capabilities are recomputed when the radio comes back on (B-LC-4).
      fake
        ..profile = FakeProfile.ios18
        ..nativeAdapterState = AdapterState.poweredOff
        ..nativeAdapterState = AdapterState.poweredOn;
      await Future<void>.delayed(Duration.zero);
      expect((await BleAdapter.instance.capabilities()).scanFilterAddress, isFalse);
      await check();
    }
  },
);
