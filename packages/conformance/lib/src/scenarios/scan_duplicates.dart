import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.duplicates — `allowDuplicates: false` emits the peer once per scan, again when its
/// advertisement data changes or `duplicateWindow` passed since it was last emitted; `true` emits
/// every report (B-SC-4). F runs the Android profile, then the iOS one (whose OS coalesces reports
/// itself unless the core asks for every report). The data change is driven on F only: on E/P the
/// peer changes its advertisement over a connection (`cmdRestartAdvertising`), which arrives with
/// connect (T-206a).
final Scenario scanDuplicates = Scenario(
  id: 'scan.duplicates',
  rules: const ['B-SC-4'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final f = ctx.fake != null;
    Future<void> check() async {
      // Once per device.
      final once = await scanFor();
      expect(once.where(isPeer), hasLength(1), reason: 'the peer is emitted once');
      if (f) {
        final ids = [for (final r in once) r.deviceId];
        expect(ids.toSet(), hasLength(ids.length), reason: 'every device once');
      }

      // Every report.
      final all = await scanFor(options: const ScanOptions(allowDuplicates: true));
      expect(all.where(isPeer).length, greaterThan(1), reason: 'allowDuplicates: every report');

      // Again after the window, never sooner.
      const window = Duration(milliseconds: 300);
      final at = <DateTime>[];
      final windowed = await BleCentral.instance
          .scan(
            options: const ScanOptions(duplicateWindow: window),
            timeout: scanWindow,
          )
          .where(isPeer)
          .map((r) {
            at.add(ctx.now());
            return r;
          })
          .toList();
      expect(windowed.length, greaterThan(1), reason: 'emitted again after the window');
      for (var i = 1; i < at.length; i++) {
        final gap = at[i].difference(at[i - 1]);
        // F: exact; elsewhere delivery jitter of the listener, not of the core, is tolerated.
        expect(
          gap,
          greaterThanOrEqualTo(f ? window : window - const Duration(milliseconds: 50)),
          reason: 'not before the window passed',
        );
      }
      if (f) expect(at, hasLength(4), reason: 'F: 0, 300, 600 and 900 ms');

      // Again when the data changes (F).
      if (ctx.fake case final fake?) {
        final peer = fake.peripherals.firstWhere((p) => p.id == fakePeer);
        final original = peer.advertisement;
        final s = record(BleCentral.instance.scan(timeout: scanWindow));
        await Future<void>.delayed(const Duration(milliseconds: 450));
        peer.advertisement = VirtualAdvertisement(
          advertisingData: AdvertiseData(
            localName: peerName,
            serviceUuids: [peerService],
            manufacturerData: const {
              peerCompany: [0x01, 0x09],
            },
          ),
          address: original.address,
        );
        await s.done;
        peer.advertisement = original;
        expect(s.errors, isEmpty);
        expect(
          [for (final r in s.results.where(isPeer)) r.advertisement.manufacturerData[peerCompany]],
          [
            [0x01, 0x02],
            [0x01, 0x09],
          ],
          reason: 'once, then once more with the new data',
        );
      }
    }

    await check();
    if (ctx.fake case final fake?) {
      await switchProfile(fake, FakeProfile.ios18);
      await check();
    }
  },
);
