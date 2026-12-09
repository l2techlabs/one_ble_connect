import 'package:plugin_platform_interface/plugin_platform_interface.dart';

/// The interface every one_ble_connect platform implementation extends.
///
/// Phase 0 placeholder: the full surface is defined by `docs/spec/api.md`
/// in Phase 1 and added in Phase 2.
abstract class OneBleConnectPlatform extends PlatformInterface {
  /// Creates a platform implementation. Subclasses must call this.
  OneBleConnectPlatform() : super(token: _token);

  static final Object _token = Object();

  static OneBleConnectPlatform _instance = _UnsupportedPlatform();

  /// The active implementation. Defaults to one that throws
  /// [UnsupportedError] until a platform package registers itself.
  static OneBleConnectPlatform get instance => _instance;

  /// Registers [instance] as the active implementation.
  static set instance(OneBleConnectPlatform instance) {
    PlatformInterface.verify(instance, _token);
    _instance = instance;
  }

  /// Returns a human-readable name and version of the host platform,
  /// for example `Android 15` or `iOS 18.2`.
  Future<String> hostPlatformVersion();
}

final class _UnsupportedPlatform extends OneBleConnectPlatform {
  @override
  Future<String> hostPlatformVersion() async =>
      throw UnsupportedError('one_ble_connect has no implementation for this platform.');
}
