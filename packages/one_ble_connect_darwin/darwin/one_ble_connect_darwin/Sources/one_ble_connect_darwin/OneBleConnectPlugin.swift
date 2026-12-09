// Copyright (c) 2026, l2techlabs. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import Foundation

#if os(iOS)
  import Flutter
#elseif os(macOS)
  import FlutterMacOS
#endif

/// iOS (later macOS) entry point of one_ble_connect. Phase 0 placeholder.
public final class OneBleConnectPlugin: NSObject, FlutterPlugin {
  public static func register(with registrar: FlutterPluginRegistrar) {
    #if os(iOS)
      let messenger = registrar.messenger()
    #else
      let messenger = registrar.messenger
    #endif
    OneBleConnectHostApiSetup.setUp(binaryMessenger: messenger, api: HostApiImpl())
  }
}

/// Host API implementation; the version source is injectable for unit tests.
final class HostApiImpl: OneBleConnectHostApi {
  private let versionSource: () -> String

  init(versionSource: @escaping () -> String = HostApiImpl.currentVersion) {
    self.versionSource = versionSource
  }

  func hostPlatformVersion() throws -> String { versionSource() }

  static func currentVersion() -> String {
    let v = ProcessInfo.processInfo.operatingSystemVersion
    #if os(iOS)
      let name = "iOS"
    #else
      let name = "macOS"
    #endif
    return "\(name) \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
  }
}
