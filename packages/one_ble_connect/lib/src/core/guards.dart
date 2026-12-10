import '../model/errors.dart';

/// Throws [BleNotSupported] for [feature] when [supported] is false, before any platform call
/// (behavior.md B-ER-2).
void requireSupported(bool supported, String feature) {
  if (!supported) throw BleNotSupported(feature: feature);
}
