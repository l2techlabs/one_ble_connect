import 'dart:math';

/// The core's only source of randomness (reconnect jitter, T-211). The testing package seeds it.
abstract final class CoreRandom {
  /// Current generator.
  static Random instance = Random();

  /// Restores an unseeded generator.
  static void reset() => instance = Random();
}
