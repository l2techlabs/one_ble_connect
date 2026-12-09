/// Conformance scenarios shared by the fake backend and real platforms.
///
/// Phase 0 skeleton: scenarios are listed in Phase 1 and written in Phase 2.
library;

import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// A single named behaviour check against a platform implementation.
typedef Scenario = ({String id, Future<void> Function(OneBleConnectPlatform platform) run});

/// Every scenario in the suite.
final List<Scenario> scenarios = <Scenario>[
  (
    id: 'smoke.hostPlatformVersion.nonEmpty',
    run: (OneBleConnectPlatform platform) async {
      final version = await platform.hostPlatformVersion();
      if (version.isEmpty) {
        throw StateError('hostPlatformVersion returned an empty string');
      }
    },
  ),
];
