import 'dart:convert';
import 'dart:typed_data';

import '../model/identifiers.dart';

/// Builds one AD payload (advertising data or scan response) in this fixed order: Flags (when
/// non-null), complete 16/32/128-bit service UUID lists, solicited lists, service data (by UUID
/// size), manufacturer data (ascending company id), tx power, local name (shortened type 0x08 when
/// [shortenedName]). No length limit is applied; callers check the 31 / 251 / 1650-byte limits.
/// Used by app tests and by one_ble_connect_testing for VirtualPeripheral raw bytes.
Uint8List encodeAdvertisingData({
  int? flags = 0x06,
  String? localName,
  bool shortenedName = false,
  List<BleUuid> serviceUuids = const [],
  List<BleUuid> solicitedServiceUuids = const [],
  Map<BleUuid, List<int>> serviceData = const {},
  Map<int, List<int>> manufacturerData = const {},
  int? txPowerLevel,
}) {
  final out = BytesBuilder(copy: false);
  void ad(int type, List<int> data) {
    if (data.length > 254) throw ArgumentError('AD structure 0x${type.toRadixString(16)} too long');
    out
      ..addByte(data.length + 1)
      ..addByte(type)
      ..add(data);
  }

  // Groups UUIDs by size (2, 4, 16 bytes) in that order; types are [t16, t32, t128].
  void uuidLists(List<BleUuid> uuids, List<int> types) {
    for (final (i, size) in const [2, 4, 16].indexed) {
      final bytes = [
        for (final u in uuids)
          if (_size(u) == size) ...u.toBytes(shortest: size != 16),
      ];
      if (bytes.isNotEmpty) ad(types[i], bytes);
    }
  }

  if (flags != null) ad(0x01, [flags & 0xff]);
  uuidLists(serviceUuids, const [0x03, 0x05, 0x07]);
  uuidLists(solicitedServiceUuids, const [0x14, 0x1f, 0x15]);
  for (final size in const [2, 4, 16]) {
    final type = switch (size) {
      2 => 0x16,
      4 => 0x20,
      _ => 0x21,
    };
    for (final MapEntry(:key, :value) in serviceData.entries) {
      if (_size(key) == size) ad(type, [...key.toBytes(shortest: size != 16), ...value]);
    }
  }
  for (final id in manufacturerData.keys.toList()..sort()) {
    ad(0xff, [id & 0xff, id >> 8 & 0xff, ...manufacturerData[id]!]);
  }
  if (txPowerLevel != null) ad(0x0a, [txPowerLevel & 0xff]);
  if (localName != null) ad(shortenedName ? 0x08 : 0x09, utf8.encode(localName));
  return out.takeBytes();
}

int _size(BleUuid uuid) {
  final alias = uuid.shortValue;
  if (alias == null) return 16;
  return alias <= 0xffff ? 2 : 4;
}
