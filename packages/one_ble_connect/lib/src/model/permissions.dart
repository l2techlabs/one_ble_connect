import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'enums.dart';

/// Result of `checkPermissions` / `requestPermissions` (api.md §2).
final class BlePermissionStatus {
  const BlePermissionStatus._(this.overall, this.details);

  /// What the permissions (and, on Android, location services) mean for the requested roles.
  /// Never `poweredOff` or `unsupported`: the radio is `prepare()`'s part.
  final BleReadiness overall;

  /// Each permission by native name, e.g. "BLUETOOTH_SCAN", "ACCESS_FINE_LOCATION",
  /// "CBManagerAuthorization". Unmodifiable.
  final Map<String, BlePermissionState> details;

  @override
  String toString() => 'BlePermissionStatus(${overall.name}, $details)';
}

/// Maps the bridge's status.
BlePermissionStatus permissionStatusFromPlatform(PlatformPermissionStatus p) =>
    BlePermissionStatus._(
      BleReadiness.values.byName(p.overall.name),
      Map.unmodifiable({
        for (final MapEntry(:key, :value) in p.details.entries)
          key: BlePermissionState.values.byName(value.name),
      }),
    );
