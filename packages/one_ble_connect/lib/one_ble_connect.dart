/// one_ble_connect: a free Bluetooth Low Energy plugin for Flutter.
///
/// The public API is specified in `docs/spec/api.md`; it lands task by task in Phase 2.
library;

export 'src/adapter.dart' show BleAdapter;
export 'src/central.dart' show BleCentral;
export 'src/model/attributes.dart';
export 'src/model/capabilities.dart' show BleCapabilities;
export 'src/model/connect.dart';
export 'src/model/devices.dart' show BleDevice, SystemConnectionEvent;
export 'src/model/enums.dart';
export 'src/model/errors.dart' hide gattStatusFromCode;
export 'src/model/identifiers.dart';
export 'src/model/log_record.dart' show BleLogRecord;
export 'src/model/permissions.dart' show BlePermissionStatus;
export 'src/model/scan.dart'
    show Advertisement, ScanFilter, ScanOptions, ScanResult, ScanThrottleGuard;
export 'src/session.dart' show BleSession;
