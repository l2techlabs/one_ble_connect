import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect/src/core/clock.dart';
import 'package:one_ble_connect/src/core/logger.dart';

void main() {
  late BleLogger logger;
  setUp(() => logger = BleLogger());
  tearDown(CoreClock.reset);

  test('default level is warning', () => expect(logger.level, BleLogLevel.warning));

  test('emits only records at or above the level (B-LG-1)', () async {
    logger.level = BleLogLevel.info;
    final got = <BleLogLevel>[];
    final sub = logger.records.listen((r) => got.add(r.level));
    for (final l in BleLogLevel.values.where((l) => l != BleLogLevel.off)) {
      logger.log(l, 'test', () => l.name);
    }
    await pumpEventQueue();
    expect(got, [BleLogLevel.info, BleLogLevel.warning, BleLogLevel.error]);
    await sub.cancel();
  });

  test('off emits nothing and does not build messages', () async {
    logger.level = BleLogLevel.off;
    var built = 0;
    final got = <BleLogRecord>[];
    final sub = logger.records.listen(got.add);
    for (final l in BleLogLevel.values) {
      logger.log(l, 'test', () {
        built++;
        return 'x';
      });
    }
    await pumpEventQueue();
    expect(got, isEmpty);
    expect(built, 0);
    await sub.cancel();
  });

  test('messages below the level are not built', () {
    logger.level = BleLogLevel.error;
    var built = false;
    logger.log(BleLogLevel.debug, 'test', () {
      built = true;
      return 'x';
    });
    expect(built, isFalse);
  });

  test('records carry time from the core clock, category, device and error (logs.record)', () {
    fakeAsync((async) {
      CoreClock.now = () => async.getClock(DateTime.utc(2026, 12, 10, 8)).now();
      logger.level = BleLogLevel.trace;
      final got = <BleLogRecord>[];
      logger.records.listen(got.add);
      async.elapse(const Duration(seconds: 2));
      logger.log(
        BleLogLevel.error,
        'gatt',
        () => 'read failed',
        deviceId: const DeviceId('AA'),
        error: const BleBusy(),
      );
      async.flushMicrotasks();
      final r = got.single;
      expect(r.time, DateTime.utc(2026, 12, 10, 8, 0, 2));
      expect(r.level, BleLogLevel.error);
      expect(r.category, 'gatt');
      expect(r.message, 'read failed');
      expect(r.deviceId, const DeviceId('AA'));
      expect(r.error, isA<BleBusy>());
    });
  });

  test('a listener may log from inside its handler (no re-entrancy error)', () async {
    logger.level = BleLogLevel.info;
    final got = <String>[];
    final sub = logger.records.listen((r) {
      got.add(r.message);
      if (r.message == 'first') logger.log(BleLogLevel.info, 't', () => 'from listener');
    });
    logger.log(BleLogLevel.info, 't', () => 'first');
    logger.log(BleLogLevel.info, 't', () => 'second');
    await pumpEventQueue();
    expect(got, ['first', 'second', 'from listener']);
    await sub.cancel();
  });

  test('logging with no listener is a no-op, not an error', () {
    logger.level = BleLogLevel.trace;
    expect(() => logger.log(BleLogLevel.info, 'scan', () => 'x'), returnsNormally);
  });

  test('raising the level after records were filtered starts emitting', () async {
    logger.level = BleLogLevel.off;
    final got = <String>[];
    final sub = logger.records.listen((r) => got.add(r.message));
    logger.log(BleLogLevel.error, 't', () => 'a');
    logger.level = BleLogLevel.debug;
    logger.log(BleLogLevel.debug, 't', () => 'b');
    await pumpEventQueue();
    expect(got, ['b']);
    await sub.cancel();
  });
}
