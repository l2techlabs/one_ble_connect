// The one place this package reaches into the core: its @internal testing entry point (ADR-0009,
// "Consequences"). Both packages live in this repository and are released together.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member

import 'dart:math';

import 'package:one_ble_connect/src/testing_hooks.dart' as hooks;

/// Hands [now] (null = system clock) and [random] (null = unseeded) to the core after a reset.
void installCore(DateTime Function()? now, Random? random) {
  hooks.resetCore();
  hooks.setCoreClock(now);
  hooks.setCoreRandom(random);
}

/// Resets the core singletons.
void resetCore() => hooks.resetCore();
