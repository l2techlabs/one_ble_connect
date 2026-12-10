// Generated from the Pigeon host API by the T-201a script; keep in sync with pigeons/ble_api.dart.
import 'dart:typed_data';

import 'ble_platform.dart';
import 'pigeon/ble_api.g.dart' as pigeon;
import 'pigeon/ble_api.g.dart' hide BleHostApi;

/// [BlePlatform] backed by the Pigeon bridge. The Android and Darwin packages register it.
class PigeonBlePlatform extends BlePlatform {
  /// Creates the bridge-backed platform. [api] is replaceable in tests.
  PigeonBlePlatform({pigeon.BleHostApi? api}) : _api = api ?? pigeon.BleHostApi();

  final pigeon.BleHostApi _api;

  @override
  Future<PlatformAdapterState> getAdapterState() => _api.getAdapterState();

  @override
  Future<PlatformCapabilities> getCapabilities() => _api.getCapabilities();

  @override
  Future<PlatformPermissionStatus> checkPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) => _api.checkPermissions(roles, scanForLocation);

  @override
  Future<PlatformPermissionStatus> requestPermissions(
    List<PlatformRole> roles,
    bool scanForLocation,
  ) => _api.requestPermissions(roles, scanForLocation);

  @override
  Future<bool> requestEnable() => _api.requestEnable();

  @override
  Future<void> openSettings(PlatformSettingsPage page) => _api.openSettings(page);

  @override
  Future<void> setNativeLogLevel(int level) => _api.setNativeLogLevel(level);

  @override
  Future<void> startScan(List<PlatformScanFilter> filters, PlatformScanSettings settings) =>
      _api.startScan(filters, settings);

  @override
  Future<void> stopScan() => _api.stopScan();

  @override
  Future<List<PlatformDevice>> systemConnectedDevices(List<String> serviceUuids) =>
      _api.systemConnectedDevices(serviceUuids);

  @override
  Future<List<PlatformDevice>> bondedDevices() => _api.bondedDevices();

  @override
  Future<List<PlatformDevice>> knownDevices(List<String> deviceIds) => _api.knownDevices(deviceIds);

  @override
  Future<void> startSystemConnectionEvents(List<String> serviceUuids, List<String> deviceIds) =>
      _api.startSystemConnectionEvents(serviceUuids, deviceIds);

  @override
  Future<void> stopSystemConnectionEvents() => _api.stopSystemConnectionEvents();

  @override
  Future<void> connect(String deviceId, PlatformConnectOptions options) =>
      _api.connect(deviceId, options);

  @override
  Future<void> disconnect(String deviceId) => _api.disconnect(deviceId);

  @override
  Future<List<PlatformService>> discoverServices(String deviceId) =>
      _api.discoverServices(deviceId);

  @override
  Future<Uint8List> readCharacteristic(String deviceId, int characteristicHandle) =>
      _api.readCharacteristic(deviceId, characteristicHandle);

  @override
  Future<void> writeCharacteristic(
    String deviceId,
    int characteristicHandle,
    Uint8List value,
    PlatformWriteType type,
  ) => _api.writeCharacteristic(deviceId, characteristicHandle, value, type);

  @override
  Future<Uint8List> readDescriptor(String deviceId, int descriptorHandle) =>
      _api.readDescriptor(deviceId, descriptorHandle);

  @override
  Future<void> writeDescriptor(String deviceId, int descriptorHandle, Uint8List value) =>
      _api.writeDescriptor(deviceId, descriptorHandle, value);

  @override
  Future<void> setNotifyMode(String deviceId, int characteristicHandle, PlatformNotifyMode mode) =>
      _api.setNotifyMode(deviceId, characteristicHandle, mode);

  @override
  Future<void> beginReliableWrite(String deviceId) => _api.beginReliableWrite(deviceId);

  @override
  Future<void> executeReliableWrite(String deviceId) => _api.executeReliableWrite(deviceId);

  @override
  Future<void> abortReliableWrite(String deviceId) => _api.abortReliableWrite(deviceId);

  @override
  Future<int> getMtu(String deviceId) => _api.getMtu(deviceId);

  @override
  Future<int> maxWriteLength(String deviceId, PlatformWriteType type) =>
      _api.maxWriteLength(deviceId, type);

  @override
  Future<int> requestMtu(String deviceId, int desired) => _api.requestMtu(deviceId, desired);

  @override
  Future<int> readRssi(String deviceId) => _api.readRssi(deviceId);

  @override
  Future<void> requestConnectionPriority(String deviceId, PlatformConnectionPriority priority) =>
      _api.requestConnectionPriority(deviceId, priority);

  @override
  Future<PlatformPhyInfo> setPreferredPhy(
    String deviceId,
    List<PlatformPhy> tx,
    List<PlatformPhy> rx,
    PlatformCodedPhyOption coded,
  ) => _api.setPreferredPhy(deviceId, tx, rx, coded);

  @override
  Future<PlatformPhyInfo> readPhy(String deviceId) => _api.readPhy(deviceId);

  @override
  Future<PlatformBondState> getBondState(String deviceId) => _api.getBondState(deviceId);

  @override
  Future<PlatformBondState> createBond(String deviceId) => _api.createBond(deviceId);

  @override
  Future<void> removeBond(String deviceId) => _api.removeBond(deviceId);

  @override
  Stream<PlatformAdapterState> get adapterStates => pigeon.adapterStates();

  @override
  Stream<PlatformScanEvent> get scanEvents => pigeon.scanEvents();

  @override
  Stream<PlatformConnectionEvent> get connectionEvents => pigeon.connectionEvents();

  @override
  Stream<PlatformGattEvent> get gattEvents => pigeon.gattEvents();

  @override
  Stream<PlatformSystemConnectionEvent> get systemConnectionEvents =>
      pigeon.systemConnectionEvents();

  @override
  Stream<PlatformLogRecord> get nativeLogs => pigeon.nativeLogs();
}
