import 'dart:typed_data';

import 'package:meta/meta.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'enums.dart';
import 'identifiers.dart';

/// One scan filter (api.md §3). A device passes when it meets every condition set here (AND);
/// `BleCentral.scan` passes a device that meets any one filter (OR). No condition = every device.
///
/// The constructor is const, so it cannot copy its inputs; the scan copies them when it starts.
final class ScanFilter {
  /// Creates a filter.
  const ScanFilter({
    this.services = const [],
    this.name,
    this.namePrefix,
    this.manufacturerId,
    this.manufacturerData,
    this.manufacturerDataMask,
    this.serviceData = const {},
    this.deviceIds = const [],
    this.address,
  });

  /// Every one of these services is advertised.
  final List<BleUuid> services;

  /// The name ([ScanResult.name]) is exactly this.
  final String? name;

  /// The name ([ScanResult.name]) starts with this.
  final String? namePrefix;

  /// Manufacturer data with this company id is present.
  final int? manufacturerId;

  /// The manufacturer payload (after the company id) starts with these bytes, compared under
  /// [manufacturerDataMask] when set. Needs [manufacturerId].
  final List<int>? manufacturerData;

  /// Bit mask for [manufacturerData], the same length; a 0 bit matches anything.
  final List<int>? manufacturerDataMask;

  /// Service data for each UUID is present and, when the value is not null, starts with it.
  final Map<BleUuid, List<int>?> serviceData;

  /// The device is one of these (portable, D-6).
  final List<DeviceId> deviceIds;

  /// Android public address only; `BleNotSupported` where `capabilities.scanFilterAddress` is
  /// false (D-6). Case-insensitive; compared with the device id, which on Android is that address.
  final String? address;
}

/// Android scan throttle guard settings (D-7; enforced by T-205b).
final class ScanThrottleGuard {
  /// Creates the guard settings.
  const ScanThrottleGuard({
    this.maxStarts = 5,
    this.window = const Duration(seconds: 30),
    this.onExceeded = ThrottleAction.wait,
  });

  /// Scan starts allowed per [window].
  final int maxStarts;

  /// Sliding window the starts are counted in.
  final Duration window;

  /// What happens over the budget.
  final ThrottleAction onExceeded;
}

/// Scan settings (api.md §3).
final class ScanOptions {
  /// Creates options.
  const ScanOptions({
    this.mode = ScanMode.balanced,
    this.allowDuplicates = false,
    this.duplicateWindow,
    this.legacyOnly = false,
    this.phy = ScanPhy.all,
    this.throttleGuard = const ScanThrottleGuard(),
  });

  /// Duty cycle; a hint (H-1).
  final ScanMode mode;

  /// Every report (true) or a device once until its data changes (false).
  final bool allowDuplicates;

  /// With [allowDuplicates] false: report a device again after this long. Must be positive
  /// (`BleInvalidArgument` otherwise); null = no window.
  final Duration? duplicateWindow;

  /// Legacy advertisements only; `BleNotSupported` where `capabilities.legacyOnlyScan` is false.
  final bool legacyOnly;

  /// PHY to scan on; non-`all` where unsupported → `BleNotSupported`: `le1M` needs
  /// `capabilities.legacyOnlyScan` (the same Android 26+ API), `leCoded` `capabilities.codedPhyScan`.
  final ScanPhy phy;

  /// Android scan throttle guard (D-7).
  final ScanThrottleGuard throttleGuard;
}

/// One received advertisement (api.md §3).
final class ScanResult {
  ScanResult._(this.deviceId, this.name, this.rssi, this.advertisement, this.timestamp);

  /// The device.
  final DeviceId deviceId;

  /// Advertised local name, else the OS-cached name.
  final String? name;

  /// Signal strength in dBm.
  final int rssi;

  /// The advertisement data.
  final Advertisement advertisement;

  /// When it was received (from the OS).
  final DateTime timestamp;
}

/// Parsed advertisement data (api.md §3).
final class Advertisement {
  Advertisement._({
    required this.localName,
    required this.serviceUuids,
    required this.solicitedServiceUuids,
    required this.manufacturerData,
    required this.serviceData,
    required this.txPowerLevel,
    required this.connectable,
    required this.rawBytes,
    required this.primaryPhy,
    required this.secondaryPhy,
  });

  /// Advertised local name.
  final String? localName;

  /// Advertised service UUIDs.
  final List<BleUuid> serviceUuids;

  /// Solicited service UUIDs.
  final List<BleUuid> solicitedServiceUuids;

  /// Manufacturer payloads (after the company id) by company id.
  final Map<int, Uint8List> manufacturerData;

  /// Service data by service UUID.
  final Map<BleUuid, Uint8List> serviceData;

  /// Advertised tx power level in dBm.
  final int? txPowerLevel;

  /// Connectable advertising; null where the OS does not report it.
  final bool? connectable;

  /// The advertisement as received; null where `capabilities.rawAdvertisementBytes` is false.
  final Uint8List? rawBytes;

  /// Primary PHY; `unknown` where not reported.
  final AdvertisementPhy primaryPhy;

  /// Secondary PHY; `none` for legacy advertising, `unknown` where not reported.
  final AdvertisementPhy secondaryPhy;
}

/// Maps a bridge result; [rawBytes] false drops the raw bytes (capability false).
@internal
ScanResult scanResultFromPlatform(PlatformScanResult r, {required bool rawBytes}) {
  final ad = Advertisement._(
    localName: r.localName,
    serviceUuids: List.unmodifiable(r.serviceUuids.map(BleUuid.parse)),
    solicitedServiceUuids: List.unmodifiable(r.solicitedServiceUuids.map(BleUuid.parse)),
    manufacturerData: Map.unmodifiable(r.manufacturerData),
    serviceData: Map.unmodifiable({
      for (final MapEntry(:key, :value) in r.serviceData.entries) BleUuid.parse(key): value,
    }),
    txPowerLevel: r.txPowerLevel,
    connectable: r.connectable,
    rawBytes: rawBytes ? r.rawBytes : null,
    primaryPhy: AdvertisementPhy.values.byName(r.primaryPhy.name),
    secondaryPhy: AdvertisementPhy.values.byName(r.secondaryPhy.name),
  );
  return ScanResult._(
    DeviceId(r.deviceId),
    r.localName ?? r.name,
    r.rssi,
    ad,
    DateTime.fromMicrosecondsSinceEpoch(r.timestampMicros),
  );
}
