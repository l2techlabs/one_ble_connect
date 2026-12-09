// Copyright (c) 2026, l2techlabs. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package com.l2techlabs.one_ble_connect

import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin

/** Android entry point of one_ble_connect. Phase 0 placeholder. */
class OneBleConnectPlugin : FlutterPlugin {
  private var host: HostApiImpl? = null

  override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    val impl = HostApiImpl { "Android ${Build.VERSION.RELEASE}" }
    OneBleConnectHostApi.setUp(binding.binaryMessenger, impl)
    host = impl
  }

  override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
    OneBleConnectHostApi.setUp(binding.binaryMessenger, null)
    host = null
  }
}

/** Host API implementation; the version source is injectable for unit tests. */
internal class HostApiImpl(private val versionSource: () -> String) : OneBleConnectHostApi {
  override fun hostPlatformVersion(): String = versionSource()
}
