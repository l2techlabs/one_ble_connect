/// one_ble_connect: a free Bluetooth Low Energy plugin for Flutter.
///
/// Phase 0 skeleton. The public API is specified in `docs/spec/api.md`
/// (Phase 1) and implemented from Phase 2 on.
library;

import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

/// Returns the host platform name and version reported by the native side.
///
/// Phase 0 placeholder used to prove the native round trip; it will be
/// removed or replaced when the real API lands.
Future<String> hostPlatformVersion() => OneBleConnectPlatform.instance.hostPlatformVersion();
