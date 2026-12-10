import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'scan_support.dart';

/// scan.nativeFailure — a native scan failure while the scan runs (Android `onScanFailed`) is one
/// error event, then close; no result follows and `isScanning` turns `false` (B-SC-6). The raw code
/// is in `nativeCode` (B-ER-1). F only: the fake fails the running scan.
final Scenario scanNativeFailure = Scenario(
  id: 'scan.nativeFailure',
  rules: const ['B-SC-6'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final cases = <(FakeErrorKind, int, String, TypeMatcher<BleException>)>[
      (FakeErrorKind.unknown, 3, 'SCAN_FAILED_INTERNAL_ERROR', isA<BleUnknownError>()),
      (
        FakeErrorKind.resourceExhausted,
        5,
        'SCAN_FAILED_OUT_OF_HARDWARE_RESOURCES',
        isA<BleResourceExhausted>(),
      ),
    ];
    for (final (kind, code, name, type) in cases) {
      final s = record(BleCentral.instance.scan());
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(s.results.where(isPeer), isNotEmpty, reason: '$name: the scan ran');
      expect(await BleCentral.instance.isScanning.first, isTrue);
      fake.failScan(kind: kind, nativeCode: code, nativeName: name);
      await s.done;
      final before = s.results.length;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(s.results, hasLength(before), reason: '$name: nothing after the error');
      expect(s.errors, [
        type.having((e) => e.nativeCode, 'nativeCode', code),
      ], reason: '$name: one error, then close');
      expect(await BleCentral.instance.isScanning.first, isFalse);
    }
  },
);
