import 'package:flutter_test/flutter_test.dart';
import 'package:one_ble_connect/one_ble_connect.dart';

import '../scenario.dart';
import 'connect_support.dart';

/// An address nothing advertises on E/P (the peer's prefix, an unused last byte).
const DeviceId absent = DeviceId('02:0B:C0:00:00:FF');

/// connect.timeout — a peer that does not advertise → `BleTimeout(connect)` at
/// `ConnectOptions.timeout`, with every reconnect policy: the initial attempt always uses the
/// timeout (B-CN-3). F: the peer stops advertising and the time is exact. E/P: an address nothing
/// advertises on; after ≥ `timeout` and ≤ `timeout` + 1 s. (iOS P needs a peripheral the OS knows,
/// T-304 decides how.)
final Scenario connectTimeout = Scenario(
  id: 'connect.timeout',
  rules: const ['B-CN-3'],
  targets: const {TargetKind.f, TargetKind.e, TargetKind.p},
  run: (ctx) async {
    final fake = ctx.fake;
    final id = fake == null ? absent : fakePeer;
    if (fake != null) fakePeerOf(fake).advertising = false;
    try {
      const timeout = Duration(seconds: 2);
      for (final policy in const <ReconnectPolicy>[
        ReconnectPolicy.none(),
        ReconnectPolicy.backoff(),
        ReconnectPolicy.system(),
      ]) {
        final start = ctx.now();
        await expectLater(
          BleCentral.instance.connect(
            id,
            options: ConnectOptions(timeout: timeout, reconnect: policy),
          ),
          throwsA(
            isA<BleTimeout>()
                .having((e) => e.operation, 'operation', BleTimeoutOperation.connect)
                .having((e) => e.after, 'after', timeout),
          ),
          reason: '${policy.runtimeType}',
        );
        final took = ctx.now().difference(start);
        if (fake != null) {
          expect(took, timeout, reason: 'F: exactly at the timeout');
        } else {
          expect(took, greaterThanOrEqualTo(timeout));
          expect(took, lessThanOrEqualTo(timeout + const Duration(seconds: 1)));
        }
        expectNoSession('no session after the timeout');
      }
      if (fake != null) {
        expect(nativeCount(fake, 'disconnect'), 3, reason: 'each native attempt was cancelled');
      }
    } finally {
      // Restored even when a check fails, so later scenarios find the peer advertising.
      if (fake != null) fakePeerOf(fake).advertising = true;
    }
  },
);
