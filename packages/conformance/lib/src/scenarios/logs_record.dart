import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_testing/one_ble_connect_testing.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// logs.record — every `BleLogRecord` has `time`, `level` and `category`; records about a session
/// (category `session`) carry its `deviceId`; failure records (warning and above from a failed
/// call) carry the `error` (B-LG-1). Activity: a connect whose discovery fails, then a connect and
/// a disconnect.
final Scenario logsRecord = Scenario(
  id: 'logs.record',
  rules: const ['B-LG-1'],
  targets: const {TargetKind.f},
  run: (ctx) async {
    final fake = ctx.fake!;
    final adapter = BleAdapter.instance;
    final records = <BleLogRecord>[];
    final start = ctx.now();
    adapter.logLevel = BleLogLevel.trace;
    final sub = adapter.logs.listen(records.add);
    try {
      fake.failNext('discoverServices', kind: FakeErrorKind.gattError, nativeCode: 0x0e);
      await expectLater(BleCentral.instance.connect(fakePeer), throwsA(isA<BleGattError>()));
      final session = await BleCentral.instance.connect(fakePeer);
      await session.disconnect();
      await Future<void>.delayed(Duration.zero); // records are delivered asynchronously
    } finally {
      await sub.cancel();
      adapter.logLevel = BleLogLevel.warning;
    }

    for (final r in records) {
      expect(r.category, isNotEmpty, reason: '$r');
      expect(r.time.isBefore(start), isFalse, reason: 'time is the core clock: $r');
      expect(r.time.isAfter(ctx.now()), isFalse, reason: 'time is the core clock: $r');
    }
    final session = records.where((r) => r.category == 'session').toList();
    expect(session, isNotEmpty, reason: 'the activity logs session records');
    for (final r in session) {
      expect(r.deviceId, fakePeer, reason: 'session records carry deviceId: $r');
    }
    final failures = session.where((r) => r.level.index >= BleLogLevel.warning.index).toList();
    expect(failures, isNotEmpty, reason: 'the failed connect is logged');
    for (final r in failures) {
      expect(r.error, isA<BleException>(), reason: 'failure records carry error: $r');
    }
    expect(
      records.map((r) => r.level).toSet(),
      containsAll(<BleLogLevel>[BleLogLevel.debug, BleLogLevel.warning]),
      reason: 'calls (debug) and the failure (warning) are both recorded',
    );
  },
);
