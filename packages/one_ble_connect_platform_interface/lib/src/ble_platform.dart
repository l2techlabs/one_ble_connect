// Hand-maintained mirror of the Pigeon host API; test/bridge_sync_test.dart fails on drift.
import 'dart:typed_data';

import 'package:plugin_platform_interface/plugin_platform_interface.dart';

import 'pigeon/ble_api.g.dart';

/// The interface every one_ble_connect platform implementation extends.
///
/// It mirrors the native bridge 1:1 (ADR-0007): no logic lives here. Every member has a default
/// that throws [UnimplementedError], so adding members later does not break implementations.
abstract class BlePlatform extends PlatformInterface {
  /// Creates a platform implementation. Subclasses must call this.
  BlePlatform() : super(token: _token);

  static final Object _token = Object();

  static BlePlatform _instance = _UnimplementedBlePlatform();

  /// The active implementation. Defaults to one that throws [UnimplementedError].
  static BlePlatform get instance => _instance;

  /// Registers [instance] as the active implementation.
  static set instance(BlePlatform instance) {
    PlatformInterface.verify(instance, _token);
    _instance = instance;
  }

  /// Native `initialize`. See pigeons/ble_api.dart.
  Future<void> initialize() async => throw UnimplementedError('initialize');

  /// Native `getAdapterState`. See pigeons/ble_api.dart.
  Future<PlatformAdapterState> getAdapterState() async =>
      throw UnimplementedError('getAdapterState');

  /// Native `getCapabilities`. See pigeons/ble_api.dart.
  Future<PlatformCapabilities> getCapabilities() async =>
      throw UnimplementedError('getCapabilities');

  /// Native `checkPermissions`. See pigeons/ble_api.dart.
  Future<PlatformPermissionStatus> checkPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) async => throw UnimplementedError('checkPermissions');

  /// Native `requestPermissions`. See pigeons/ble_api.dart.
  Future<PlatformPermissionStatus> requestPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) async => throw UnimplementedError('requestPermissions');

  /// Native `requestEnable`. See pigeons/ble_api.dart.
  Future<bool> requestEnable() async => throw UnimplementedError('requestEnable');

  /// Native `openSettings`. See pigeons/ble_api.dart.
  Future<void> openSettings(PlatformSettingsPage page) async =>
      throw UnimplementedError('openSettings');

  /// Native `setNativeLogLevel`. See pigeons/ble_api.dart.
  Future<void> setNativeLogLevel(int level) async => throw UnimplementedError('setNativeLogLevel');

  /// Native `startScan`. See pigeons/ble_api.dart.
  Future<void> startScan(
    int scanId,
    List<PlatformScanFilter> filters,
    PlatformScanSettings settings,
  ) async => throw UnimplementedError('startScan');

  /// Native `stopScan`. See pigeons/ble_api.dart.
  Future<void> stopScan() async => throw UnimplementedError('stopScan');

  /// Native `systemConnectedDevices`. See pigeons/ble_api.dart.
  Future<List<PlatformDevice>> systemConnectedDevices(List<String> serviceUuids) async =>
      throw UnimplementedError('systemConnectedDevices');

  /// Native `bondedDevices`. See pigeons/ble_api.dart.
  Future<List<PlatformDevice>> bondedDevices() async => throw UnimplementedError('bondedDevices');

  /// Native `knownDevices`. See pigeons/ble_api.dart.
  Future<List<PlatformDevice>> knownDevices(List<String> deviceIds) async =>
      throw UnimplementedError('knownDevices');

  /// Native `startSystemConnectionEvents`. See pigeons/ble_api.dart.
  Future<void> startSystemConnectionEvents(
    List<String> serviceUuids,
    List<String> deviceIds,
  ) async => throw UnimplementedError('startSystemConnectionEvents');

  /// Native `stopSystemConnectionEvents`. See pigeons/ble_api.dart.
  Future<void> stopSystemConnectionEvents() async =>
      throw UnimplementedError('stopSystemConnectionEvents');

  /// Native `connect`. See pigeons/ble_api.dart.
  Future<void> connect(String deviceId, PlatformConnectOptions options) async =>
      throw UnimplementedError('connect');

  /// Native `disconnect`. See pigeons/ble_api.dart.
  Future<void> disconnect(String deviceId) async => throw UnimplementedError('disconnect');

  /// Native `discoverServices`. See pigeons/ble_api.dart.
  Future<List<PlatformService>> discoverServices(String deviceId) async =>
      throw UnimplementedError('discoverServices');

  /// Native `readCharacteristic`. See pigeons/ble_api.dart.
  Future<Uint8List> readCharacteristic(String deviceId, int characteristicHandle) async =>
      throw UnimplementedError('readCharacteristic');

  /// Native `writeCharacteristic`. See pigeons/ble_api.dart.
  Future<void> writeCharacteristic(
    String deviceId,
    int characteristicHandle,
    Uint8List value,
    PlatformWriteType type,
  ) async => throw UnimplementedError('writeCharacteristic');

  /// Native `readDescriptor`. See pigeons/ble_api.dart.
  Future<Uint8List> readDescriptor(String deviceId, int descriptorHandle) async =>
      throw UnimplementedError('readDescriptor');

  /// Native `writeDescriptor`. See pigeons/ble_api.dart.
  Future<void> writeDescriptor(String deviceId, int descriptorHandle, Uint8List value) async =>
      throw UnimplementedError('writeDescriptor');

  /// Native `setNotifyMode`. See pigeons/ble_api.dart.
  Future<void> setNotifyMode(
    String deviceId,
    int characteristicHandle,
    PlatformNotifyMode mode,
  ) async => throw UnimplementedError('setNotifyMode');

  /// Native `beginReliableWrite`. See pigeons/ble_api.dart.
  Future<void> beginReliableWrite(String deviceId) async =>
      throw UnimplementedError('beginReliableWrite');

  /// Native `executeReliableWrite`. See pigeons/ble_api.dart.
  Future<void> executeReliableWrite(String deviceId) async =>
      throw UnimplementedError('executeReliableWrite');

  /// Native `abortReliableWrite`. See pigeons/ble_api.dart.
  Future<void> abortReliableWrite(String deviceId) async =>
      throw UnimplementedError('abortReliableWrite');

  /// Native `getMtu`. See pigeons/ble_api.dart.
  Future<int> getMtu(String deviceId) async => throw UnimplementedError('getMtu');

  /// Native `maxWriteLength`. See pigeons/ble_api.dart.
  Future<int> maxWriteLength(String deviceId, PlatformWriteType type) async =>
      throw UnimplementedError('maxWriteLength');

  /// Native `requestMtu`. See pigeons/ble_api.dart.
  Future<int> requestMtu(String deviceId, int desired) async =>
      throw UnimplementedError('requestMtu');

  /// Native `readRssi`. See pigeons/ble_api.dart.
  Future<int> readRssi(String deviceId) async => throw UnimplementedError('readRssi');

  /// Native `requestConnectionPriority`. See pigeons/ble_api.dart.
  Future<void> requestConnectionPriority(
    String deviceId,
    PlatformConnectionPriority priority,
  ) async => throw UnimplementedError('requestConnectionPriority');

  /// Native `setPreferredPhy`. See pigeons/ble_api.dart.
  Future<PlatformPhyInfo> setPreferredPhy(
    String deviceId,
    List<PlatformPhy> tx,
    List<PlatformPhy> rx,
    PlatformCodedPhyOption coded,
  ) async => throw UnimplementedError('setPreferredPhy');

  /// Native `readPhy`. See pigeons/ble_api.dart.
  Future<PlatformPhyInfo> readPhy(String deviceId) async => throw UnimplementedError('readPhy');

  /// Native `getBondState`. See pigeons/ble_api.dart.
  Future<PlatformBondState> getBondState(String deviceId) async =>
      throw UnimplementedError('getBondState');

  /// Native `createBond`. See pigeons/ble_api.dart.
  Future<PlatformBondState> createBond(String deviceId) async =>
      throw UnimplementedError('createBond');

  /// Native `removeBond`. See pigeons/ble_api.dart.
  Future<void> removeBond(String deviceId) async => throw UnimplementedError('removeBond');

  /// Native event stream `adapterStates`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformAdapterState> get adapterStates => throw UnimplementedError('adapterStates');

  /// Native event stream `scanEvents`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformScanEvent> get scanEvents => throw UnimplementedError('scanEvents');

  /// Native event stream `connectionEvents`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformConnectionEvent> get connectionEvents =>
      throw UnimplementedError('connectionEvents');

  /// Native event stream `gattEvents`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformGattEvent> get gattEvents => throw UnimplementedError('gattEvents');

  /// Native event stream `systemConnectionEvents`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformSystemConnectionEvent> get systemConnectionEvents =>
      throw UnimplementedError('systemConnectionEvents');

  /// Native event stream `nativeLogs`. Broadcast; one native subscription shared by all listeners.
  Stream<PlatformLogRecord> get nativeLogs => throw UnimplementedError('nativeLogs');
}

final class _UnimplementedBlePlatform extends BlePlatform {}
