import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'identifiers.dart';

/// A device the OS knows, from `BleCentral.systemConnectedDevices`, `bondedDevices` or
/// `knownDevices` (api.md §3). Connect it with `BleCentral.connect(device.id)`.
final class BleDevice {
  BleDevice._(this.id, this.name);

  /// The device.
  final DeviceId id;

  /// The OS-cached name, if any.
  final String? name;

  @override
  String toString() => 'BleDevice($id, $name)';
}

/// An OS connect or disconnect of a device, from `BleCentral.systemConnectionEvents` (api.md §3).
final class SystemConnectionEvent {
  SystemConnectionEvent._(this.id, this.connected);

  /// The device.
  final DeviceId id;

  /// True when the OS connected it, false when it disconnected.
  final bool connected;

  @override
  String toString() => 'SystemConnectionEvent($id, connected: $connected)';
}

/// Maps a bridge device.
@internal
BleDevice deviceFromPlatform(PlatformDevice d) => BleDevice._(DeviceId(d.deviceId), d.name);

/// Maps a bridge system connection event.
@internal
SystemConnectionEvent systemConnectionEventFromPlatform(PlatformSystemConnectionEvent e) =>
    SystemConnectionEvent._(DeviceId(e.deviceId), e.connected);
