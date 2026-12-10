import 'scenario.dart';
import 'scenarios/adapter_capabilities_refresh.dart';
import 'scenarios/adapter_capabilities_values.dart';
import 'scenarios/adapter_location_off.dart';
import 'scenarios/adapter_location_off_scan_for_location.dart';
import 'scenarios/adapter_open_settings.dart';
import 'scenarios/adapter_permissions_details.dart';
import 'scenarios/adapter_prepare_misconfigured.dart';
import 'scenarios/adapter_prepare_ready.dart';
import 'scenarios/adapter_prepare_states.dart';
import 'scenarios/adapter_request_enable.dart';
import 'scenarios/adapter_state_getter.dart';
import 'scenarios/adapter_state_initial.dart';
import 'scenarios/adapter_state_ios_resetting.dart';
import 'scenarios/adapter_state_unknown_unauthorized.dart';
import 'scenarios/adapter_state_unknown_wait.dart';
import 'scenarios/central_known_devices.dart';
import 'scenarios/central_sessions.dart';
import 'scenarios/central_system_connected.dart';
import 'scenarios/central_system_connection_events.dart';
import 'scenarios/central_system_connection_events_one_filter.dart';
import 'scenarios/connect_basic.dart';
import 'scenarios/connect_cancel.dart';
import 'scenarios/connect_cancel_noop.dart';
import 'scenarios/connect_disconnect_idempotent.dart';
import 'scenarios/connect_discovery_failure.dart';
import 'scenarios/connect_failure.dart';
import 'scenarios/connect_mtu_failure_non_fatal.dart';
import 'scenarios/connect_multi.dart';
import 'scenarios/connect_options.dart';
import 'scenarios/connect_same_id.dart';
import 'scenarios/connect_states.dart';
import 'scenarios/connect_timeout.dart';
import 'scenarios/errors_unsupported_early.dart';
import 'scenarios/logs_level.dart';
import 'scenarios/logs_record.dart';
import 'scenarios/scan_advertisement_parse.dart';
import 'scenarios/scan_duplicates.dart';
import 'scenarios/scan_filter_address.dart';
import 'scenarios/scan_filter_device_ids.dart';
import 'scenarios/scan_filter_manufacturer.dart';
import 'scenarios/scan_filter_name.dart';
import 'scenarios/scan_filter_name_prefix.dart';
import 'scenarios/scan_filter_or.dart';
import 'scenarios/scan_filter_service.dart';
import 'scenarios/scan_filter_service_data.dart';
import 'scenarios/scan_is_scanning.dart';
import 'scenarios/scan_mode_hint.dart';
import 'scenarios/scan_native_failure.dart';
import 'scenarios/scan_second_listen.dart';
import 'scenarios/scan_single.dart';
import 'scenarios/scan_throttle_fail.dart';
import 'scenarios/scan_throttle_native.dart';
import 'scenarios/scan_throttle_wait.dart';
import 'scenarios/scan_timeout.dart';
import 'scenarios/scan_unsupported_option.dart';

/// Every registered scenario, in run order. Add one file under scenarios/ and one entry here.
final List<Scenario> scenarios = <Scenario>[
  adapterStateInitial,
  adapterStateGetter,
  adapterStateIosResetting,
  adapterStateUnknownWait,
  adapterStateUnknownUnauthorized,
  adapterCapabilitiesRefresh,
  adapterCapabilitiesValues,
  adapterRequestEnable,
  adapterOpenSettings,
  adapterPermissionsDetails,
  adapterPrepareReady,
  adapterPrepareStates,
  adapterPrepareMisconfigured,
  adapterLocationOff,
  adapterLocationOffScanForLocation,
  errorsUnsupportedEarly,
  logsLevel,
  logsRecord,
  scanSingle,
  scanSecondListen,
  scanTimeout,
  scanIsScanning,
  scanFilterService,
  scanFilterName,
  scanFilterNamePrefix,
  scanFilterManufacturer,
  scanFilterServiceData,
  scanFilterDeviceIds,
  scanFilterOr,
  scanFilterAddress,
  scanDuplicates,
  scanThrottleWait,
  scanThrottleFail,
  scanThrottleNative,
  scanNativeFailure,
  scanUnsupportedOption,
  scanModeHint,
  scanAdvertisementParse,
  connectBasic,
  connectOptions,
  connectStates,
  connectSameId,
  connectTimeout,
  connectCancel,
  connectCancelNoop,
  connectFailure,
  connectMtuFailureNonFatal,
  connectMulti,
  connectDiscoveryFailure,
  connectDisconnectIdempotent,
  centralSessions,
  centralSystemConnected,
  centralKnownDevices,
  centralSystemConnectionEvents,
  centralSystemConnectionEventsOneFilter,
];
