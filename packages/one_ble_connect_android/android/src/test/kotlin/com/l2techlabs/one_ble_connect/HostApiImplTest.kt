// Copyright (c) 2026, l2techlabs. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

package com.l2techlabs.one_ble_connect

import kotlin.test.Test
import kotlin.test.assertEquals

internal class HostApiImplTest {
  @Test
  fun hostPlatformVersion_returnsVersionSourceValue() {
    assertEquals("Android 15", HostApiImpl { "Android 15" }.hostPlatformVersion())
  }
}
