# ADR-0008 · Public API of the helpers library

Status: **accepted (maintainer, 2026-12-10)** · Date: 2026-12-10 · Tasks: T-217, T-218, T-219 ·
Spec: api.md §10.1

## Context
G1 approved api.md §0–§9 and §11–§13 and left the helpers library (§10) for Phase 2. After G1 every
public API addition needs an ADR and approval. PLAN.md §2 puts SIG names, an advertisement parser,
iBeacon / Eddystone / AltBeacon parsers, `ByteReader`/`ByteWriter` and profile codecs in 1.0.
Sources are only the Bluetooth SIG specifications (Core Specification Supplement, GATT Specification
Supplement, Assigned Numbers), Google's Eddystone specification, the AltBeacon specification,
Apple's published iBeacon layout and the Dart docs.

## Decision (proposed)
Adopt api.md §10.1. Key choices:
1. **Separate pure-Dart library** `helpers.dart`, platform-neutral. Unused → tree-shaken: the T-217
   check keeps "imported but unused" within 1 KiB of "not imported".
2. **Error rules.** Parsers and decoders throw only `FormatException`; reserved flag bits are
   ignored, reserved values returned raw; constructors and encoders throw `RangeError` /
   `ArgumentError`; `tryParse` never throws.
3. **medfloat16 / medfloat32** (GSS names for IEEE 11073-20601 SFLOAT / FLOAT) return a `MedFloat`
   value type: exact mantissa and exponent, or NaN, NRes, ±INFINITY, reserved; plus `double value`.
   The writer takes `{int? exponent}` and rounds half away from zero; without an exponent it writes
   the canonical form (fewest digits that represent the rounded value exactly, 0.1 → (1, −1)); finite
   mantissas stay clear of the special bit patterns. Codec types, `BleDateTime` and `MedFloat` have
   value equality, so `decode(encode(x)) == x` holds. `uint64` is dropped (not exact on the web; no codec needs it).
4. **Advertisement parsing** is one top-level function, `parseAdvertisement`, returning the plugin's
   `Advertisement`. A zero-length AD structure ends the significant part (padding, not an error);
   the complete name beats the shortened one; a repeated manufacturer id or service-data UUID: the
   last wins; `connectable` is `null`, PHYs `unknown`, `rawBytes` the input. No public `AdStructure`.
   A matching `encodeAdvertisingData` builds AD payloads (for app tests and the testing package).
5. **Beacons.** iBeacon and Eddystone fields are big-endian (the iBeacon UUID in canonical string
   order, not `BleUuid.fromBytes`); measured power / ranging data are int8. Eddystone TLM: battery `0`
   and temperature `0x8000` → `null`, counters uint32, uptime in 0.1 s units, only version 0x00
   parsed (encrypted TLM → `null`). URL scheme prefixes and expansion codes are listed in the spec.
   Eddystone-EID moves to BACKLOG.
6. **Codecs**: the ten in T-219, each with a public constructor, a `decode` factory and `encode`.
   Generic names carry the `Ble` prefix (`BleBatteryLevel`, `BleTemperature`, …) so they don't clash
   with app types. GATT Date Time is `BleDateTime` (wall-clock fields; unknown year/month/day → `null`;
   `toLocalDateTime()`). "Value not known" sentinels map to `null` (Temperature 0x8000, Humidity
   0xFFFF, Weight 0xFFFF). Weight Scale's unit flag sets weight and height units together
   (`BleWeightUnits.si` / `imperial`). Glucose exposes the "context information follows" flag. Heart
   Rate encodes uint8 when bpm ≤ 255 unless `forceUint16`. Wrapping 1/1024 s event times and RR
   intervals stay raw ints so they round-trip exactly.
7. **Shape.** Static-only classes only as a namespace of constants (`BleUuids`); AD parsing and
   encoding are top-level functions; beacons keep `tryParse` on their own type.

## Consequences
- T-217–T-219 can start once this is approved; their tests come from the SIG, Eddystone and
  AltBeacon specification examples.
- `Advertisement` gets an internal (non-public) construction path so `parseAdvertisement` can build
  it; its public surface is unchanged.
- `BleUuid.fromBytes` stays little-endian (air order); beacon code must not use it for big-endian UUIDs.
- The public surface is sizeable (about 30 types); it freezes at `1.0.0-beta.1` with the rest of the API.

## Open questions for the maintainer
- **Q-a SIG names.** `sigName` needs the Assigned Numbers. Proposal: a pinned generator script in
  `tool/` reads the SIG's assigned-numbers files (pinned version) and writes a committed Dart table;
  `tool/verify` checks it is up to date like other generated code. Questions: (1) scope — the full
  table (all services, characteristics, descriptors; tens of KiB in apps that call `sigName`, still
  within the 1 KiB check for apps that only import the library) or only the UUIDs in `BleUuids`;
  (2) the licence terms of the SIG assigned-numbers files must allow redistributing the generated
  names in a BSD-3-Clause package — confirm, or let me check the terms first and report back.
- **Q-b iBeacon.** The parser is pure Dart and platform-neutral. CoreBluetooth withholds iBeacon
  manufacturer data from scan results, so in practice it only matters for Android scans (a fact,
  not a restriction the code imposes). Questions: (1) may a public class be named `IBeacon` (Apple
  trademark), or should it be renamed (e.g. `AppleProximityBeacon`); (2) Apple licenses the iBeacon
  format through its own program — parse the publicly documented layout, or drop iBeacon? The
  Eddystone and AltBeacon specifications are Apache-2.0, so only iBeacon needs a decision.
- **Q-c Deferral candidates.** All ten codecs stay in scope per PLAN. If Phase 2 runs long, Blood
  Pressure and Glucose (most fields, medical flags, raw status bit fields) are the first to defer to
  a minor release.

## Maintainer answers (2026-12-10)
- Approved as written.
- Q-a: check the SIG assigned-numbers licence first and report back; full table only if redistribution
  in a BSD-3-Clause package is allowed, else `BleUuids` names only. (First step of T-217.)
- Q-b: parse the publicly documented frame layout, class named `AppleProximityBeacon`; docs mention
  iBeacon only descriptively.
- Q-c: all ten codecs stay in scope.
- 2026-12-10 Q-a result (T-217 step 1): the SIG assigned-numbers YAML files (bitbucket.org/bluetooth-SIG/public)
  carry the notice "This document is proprietary to Bluetooth SIG … The furnishing of this document does not
  grant any license to any intellectual property of Bluetooth SIG or its members", and bluetooth.com's terms
  give non-members only an evaluation licence. No redistribution right → fallback applies: `sigName` covers
  only the UUIDs in `BleUuids`, with names written by hand; no generated table.
