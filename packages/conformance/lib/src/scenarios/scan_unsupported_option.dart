import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.unsupportedOption — `legacyOnly` and a non-`all` `phy` where the capability is false fail
/// `scan()` with `BleNotSupported` as the only event, before any native scan; where it is true the
/// scan runs (B-SC-8, B-ER-2). `legacyOnly` and `phy: le1M` need `legacyOnlyScan` (choosing
/// legacy-only or a PHY is the same Android 26+ scan control; iOS has neither, although it scans
/// extended advertising), `leCoded` needs `codedPhyScan`. F runs Android 34 (all supported),
/// Android 24 (none) and iOS 18 (none: `le1M` too is `BleNotSupported`).
final Scenario scanUnsupportedOption = Scenario(
  id: 'scan.unsupportedOption',
  rules: const ['B-SC-8'],
  targets: const {TargetKind.f, TargetKind.p},
  run: (ctx) async {
    var unsupported = 0;
    var supported = 0;
    Future<void> check() async {
      final caps = await BleAdapter.instance.capabilities();
      final cases = <String, (bool, ScanOptions)>{
        'legacyOnly': (caps.legacyOnlyScan, const ScanOptions(legacyOnly: true)),
        'phy le1M': (caps.legacyOnlyScan, const ScanOptions(phy: ScanPhy.le1M)),
        'phy leCoded': (caps.codedPhyScan, const ScanOptions(phy: ScanPhy.leCoded)),
      };
      for (final MapEntry(key: what, value: (ok, options)) in cases.entries) {
        ctx.fake?.clearCalls();
        final s = record(BleCentral.instance.scan(options: options, timeout: scanWindow));
        await s.done;
        if (ok) {
          supported++;
          expect(s.errors, isEmpty, reason: '$what is supported: the scan runs');
        } else {
          unsupported++;
          expect(s.errors, [isA<BleNotSupported>()], reason: '$what: one error, then close');
          expect(s.results, isEmpty);
          if (ctx.fake case final fake?) {
            expect(nativeStarts(fake), isEmpty, reason: '$what: no native scan');
          }
        }
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      await switchProfile(fake, FakeProfile.android24);
      await check();
      await switchProfile(fake, FakeProfile.ios18);
      await check();
      expect(supported, 3, reason: 'F: Android 34 all three');
      expect(unsupported, 6, reason: 'F: Android 24 and iOS 18 all three (iOS le1M included)');
    }
  },
);
