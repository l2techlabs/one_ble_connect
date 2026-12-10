# CocoaPods spec for the Darwin implementation. SwiftPM: see one_ble_connect_darwin/Package.swift.
Pod::Spec.new do |s|
  s.name             = 'one_ble_connect_darwin'
  s.version          = '0.0.1' # not used by Flutter; the Dart package version is authoritative
  s.summary          = 'iOS implementation of the one_ble_connect Bluetooth Low Energy plugin.'
  s.homepage         = 'https://github.com/l2techlabs/one_ble_connect'
  s.license          = { :type => 'BSD-3-Clause', :file => '../LICENSE' }
  s.author           = { 'l2techlabs' => 'https://github.com/l2techlabs' }
  s.source           = { :path => '.' }
  s.source_files     = 'one_ble_connect_darwin/Sources/one_ble_connect_darwin/**/*.swift'
  s.resource_bundles = { 'one_ble_connect_darwin_privacy' => ['one_ble_connect_darwin/Sources/one_ble_connect_darwin/PrivacyInfo.xcprivacy'] }
  s.ios.dependency 'Flutter'
  s.ios.deployment_target = '13.0'
  # Stage 2: s.osx.dependency 'FlutterMacOS' and s.osx.deployment_target.
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.9'
end
