import 'identifiers.dart';

/// Properties of a GATT characteristic (api.md §4.1).
final class CharacteristicProperties {
  /// Properties a definition can declare. The client-side-only flags are false.
  const CharacteristicProperties({
    this.read = false,
    this.write = false,
    this.writeWithoutResponse = false,
    this.notify = false,
    this.indicate = false,
  }) : authenticatedSignedWrites = false,
       broadcast = false,
       extendedProperties = false;

  /// Readable.
  final bool read;

  /// Writable with response.
  final bool write;

  /// Writable without response.
  final bool writeWithoutResponse;

  /// Supports notifications.
  final bool notify;

  /// Supports indications.
  final bool indicate;

  /// Authenticated signed writes (client side only, from discovery).
  final bool authenticatedSignedWrites;

  /// Broadcast (client side only, from discovery).
  final bool broadcast;

  /// Extended properties descriptor present (client side only, from discovery).
  final bool extendedProperties;

  @override
  bool operator ==(Object other) =>
      other is CharacteristicProperties &&
      other.read == read &&
      other.write == write &&
      other.writeWithoutResponse == writeWithoutResponse &&
      other.notify == notify &&
      other.indicate == indicate &&
      other.authenticatedSignedWrites == authenticatedSignedWrites &&
      other.broadcast == broadcast &&
      other.extendedProperties == extendedProperties;

  @override
  int get hashCode => Object.hash(
    read,
    write,
    writeWithoutResponse,
    notify,
    indicate,
    authenticatedSignedWrites,
    broadcast,
    extendedProperties,
  );
}

/// Access permissions of a local or virtual attribute (api.md §6).
final class GattPermissions {
  /// Creates permissions; everything is denied by default.
  const GattPermissions({
    this.read = false,
    this.write = false,
    this.encryptedRead = false,
    this.encryptedWrite = false,
  });

  /// Readable.
  final bool read;

  /// Writable.
  final bool write;

  /// Readable only over an encrypted (bonded) link.
  final bool encryptedRead;

  /// Writable only over an encrypted (bonded) link.
  final bool encryptedWrite;

  @override
  bool operator ==(Object other) =>
      other is GattPermissions &&
      other.read == read &&
      other.write == write &&
      other.encryptedRead == encryptedRead &&
      other.encryptedWrite == encryptedWrite;

  @override
  int get hashCode => Object.hash(read, write, encryptedRead, encryptedWrite);
}

/// One advertising payload: advertising data or scan response (api.md §6).
///
/// The constructor is const, so it cannot copy its inputs: the getters return the caller's own
/// collections. Do not modify them after passing them in.
final class AdvertiseData {
  /// Creates a payload.
  const AdvertiseData({
    this.localName,
    this.serviceUuids = const [],
    this.manufacturerData = const {},
    this.serviceData = const {},
    this.includeTxPower = false,
  });

  /// Local name, if advertised.
  final String? localName;

  /// Complete list of service UUIDs.
  final List<BleUuid> serviceUuids;

  /// Manufacturer data by company id.
  final Map<int, List<int>> manufacturerData;

  /// Service data by service UUID.
  final Map<BleUuid, List<int>> serviceData;

  /// Whether the tx power level is included.
  final bool includeTxPower;
}
