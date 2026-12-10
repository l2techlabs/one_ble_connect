// Copyright (c) 2026, l2techlabs. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import Foundation

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// iOS (later macOS) entry point of one_ble_connect. The bridge (BleApi.g.swift) is generated in
/// T-201a; the native implementation is registered here from Phase 4 (T-402 on). Until then Dart
/// calls fail with a channel error, which the core maps to a BleException.
public final class OneBleConnectPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {}
}
