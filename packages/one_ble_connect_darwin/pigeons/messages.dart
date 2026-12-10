// Pigeon schema for the Darwin (iOS, later macOS) host API. Regenerate with `tool/codegen`.
// Phase 0 placeholder; replaced by the real schema in Phase 2.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/messages.g.dart',
    dartPackageName: 'one_ble_connect_darwin',
    swiftOut: 'darwin/one_ble_connect_darwin/Sources/one_ble_connect_darwin/Messages.g.swift',
    swiftOptions: SwiftOptions(),
    copyrightHeader: 'pigeons/copyright.txt',
  ),
)
@HostApi()
abstract class OneBleConnectHostApi {
  String hostPlatformVersion();
}
