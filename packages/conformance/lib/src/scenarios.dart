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
import 'scenarios/errors_unsupported_early.dart';
import 'scenarios/logs_level.dart';

/// Every registered scenario, in run order. Add one file under scenarios/ and one entry here.
final List<Scenario> scenarios = <Scenario>[
  adapterStateInitial,
  adapterStateGetter,
  adapterStateIosResetting,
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
];
