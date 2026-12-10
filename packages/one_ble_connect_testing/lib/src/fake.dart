// The fake backend (api.md §10.2, ADR-0009): FakeBle and the virtual devices share private state,
// so they form one library.
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:one_ble_connect/helpers.dart';
import 'package:one_ble_connect/one_ble_connect.dart';
import 'package:one_ble_connect_platform_interface/one_ble_connect_platform_interface.dart';

import 'core_hooks.dart';
import 'fake_profile.dart';
import 'obc_conf.dart';

part 'conformance_peer.dart';
part 'fake_adapter.dart';
part 'fake_ble.dart';
part 'fake_connection.dart';
part 'fake_gatt.dart';
part 'fake_security.dart';
part 'virtual_peripheral.dart';
