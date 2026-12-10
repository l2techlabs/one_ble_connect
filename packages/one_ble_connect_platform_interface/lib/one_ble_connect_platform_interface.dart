/// Platform interface for the one_ble_connect plugin.
///
/// Platform packages extend `BlePlatform`. Apps use the `one_ble_connect` package instead.
library;

export 'src/ble_platform.dart';
export 'src/pigeon/ble_api.g.dart'
    hide
        BleHostApi,
        adapterStates,
        scanEvents,
        connectionEvents,
        gattEvents,
        systemConnectionEvents,
        nativeLogs;
