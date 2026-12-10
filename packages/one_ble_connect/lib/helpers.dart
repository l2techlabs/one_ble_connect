/// Pure-Dart helpers for one_ble_connect (api.md §10.1). Import separately from the main library.
///
/// T-215a adds `encodeAdvertisingData` (needed by the testing package); the rest of §10.1 lands in
/// T-217 – T-219.
library;

export 'src/helpers/advertising_data.dart' show encodeAdvertisingData;
