import 'dart:typed_data';

/// Opaque, platform-defined device identifier (api.md §0.5, §1).
///
/// A MAC address on Android, a per-app UUID on iOS; the format may change. Store and compare it,
/// never parse it.
extension type const DeviceId(String value) {}

const String _baseSuffix = '-0000-1000-8000-00805f9b34fb';
final RegExp _hex = RegExp(r'^[0-9a-f]+$');

/// A Bluetooth UUID, always held in its full 128-bit canonical form (api.md §1).
final class BleUuid implements Comparable<BleUuid> {
  const BleUuid._(this.value);

  /// Parses `"180d"` (16-bit), `"1234abcd"` (32-bit) or a full UUID with or without dashes, in any
  /// case. Throws [FormatException] otherwise.
  factory BleUuid.parse(String text) {
    final t = text.trim().toLowerCase();
    if ((t.length == 4 || t.length == 8) && _hex.hasMatch(t)) {
      return BleUuid.short(int.parse(t, radix: 16));
    }
    final compact = t.replaceAll('-', '');
    final dashedOk =
        !t.contains('-') ||
        (t.length == 36 && t[8] == '-' && t[13] == '-' && t[18] == '-' && t[23] == '-');
    if (compact.length == 32 && _hex.hasMatch(compact) && dashedOk) {
      return BleUuid._(_dash(compact));
    }
    throw FormatException('Not a Bluetooth UUID', text);
  }

  /// A 16- or 32-bit SIG alias on the Bluetooth base UUID.
  factory BleUuid.short(int value) {
    if (value < 0 || value > 0xffffffff) {
      throw ArgumentError.value(value, 'value', 'must fit in 32 bits');
    }
    return BleUuid._('${value.toRadixString(16).padLeft(8, '0')}$_baseSuffix');
  }

  /// From 2, 4 or 16 bytes in little-endian order (as on air).
  factory BleUuid.fromBytes(List<int> bytes) {
    if (bytes.any((b) => b < 0 || b > 0xff)) {
      throw ArgumentError.value(bytes, 'bytes', 'values must be bytes');
    }
    switch (bytes.length) {
      case 2:
        return BleUuid.short(bytes[0] | bytes[1] << 8);
      case 4:
        return BleUuid.short(bytes[0] | bytes[1] << 8 | bytes[2] << 16 | bytes[3] << 24);
      case 16:
        final hex = bytes.reversed.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
        return BleUuid._(_dash(hex));
      default:
        throw ArgumentError.value(bytes.length, 'bytes.length', 'must be 2, 4 or 16');
    }
  }

  /// Canonical lower-case 36-character form.
  final String value;

  /// The 16/32-bit alias if this UUID is on the Bluetooth base UUID, else null.
  int? get shortValue =>
      value.endsWith(_baseSuffix) ? int.parse(value.substring(0, 8), radix: 16) : null;

  /// Little-endian bytes: the shortest alias (2 or 4 bytes) when [shortest] and on the base UUID,
  /// else all 16. Returns a new list each time.
  Uint8List toBytes({bool shortest = true}) {
    final alias = shortValue;
    if (shortest && alias != null) {
      final length = alias <= 0xffff ? 2 : 4;
      return Uint8List.fromList([for (var i = 0; i < length; i++) alias >> (8 * i) & 0xff]);
    }
    final hex = value.replaceAll('-', '');
    return Uint8List.fromList([
      for (var i = 30; i >= 0; i -= 2) int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
  }

  static String _dash(String h) =>
      '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';

  @override
  int compareTo(BleUuid other) => value.compareTo(other.value);

  @override
  bool operator ==(Object other) => other is BleUuid && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
