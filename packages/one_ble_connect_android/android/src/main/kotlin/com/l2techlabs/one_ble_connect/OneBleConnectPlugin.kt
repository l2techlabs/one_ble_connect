// Copyright (c) 2026, l2techlabs. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package com.l2techlabs.one_ble_connect

import io.flutter.embedding.engine.plugins.FlutterPlugin

/**
 * Android entry point of one_ble_connect. The bridge (BleApi.g.kt) is generated in T-201a; the
 * native implementation is registered here from Phase 4 (T-401 on). Until then Dart calls fail
 * with a channel error, which the core maps to a BleException.
 */
class OneBleConnectPlugin : FlutterPlugin {
  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {}

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {}
}
