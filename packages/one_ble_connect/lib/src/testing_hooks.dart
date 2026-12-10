import 'dart:math';

import 'package:meta/meta.dart';

import 'core/clock.dart';
import 'core/random.dart';

// The single entry point from package:one_ble_connect_testing into the core (ADR-0009,
// "Consequences"). Not exported; apps never see it. Later tasks extend [resetCore] with the
// singletons they add (BleAdapter, BleCentral, …).

/// Replaces the core's clock; null restores the system clock.
@internal
void setCoreClock(DateTime Function()? now) {
  if (now == null) {
    CoreClock.reset();
  } else {
    CoreClock.now = now;
  }
}

/// Replaces the core's random generator; null restores an unseeded one.
@internal
void setCoreRandom(Random? random) {
  if (random == null) {
    CoreRandom.reset();
  } else {
    CoreRandom.instance = random;
  }
}

/// Resets every core singleton to its initial state: system clock, unseeded random.
@internal
void resetCore() {
  CoreClock.reset();
  CoreRandom.reset();
}
