# one_ble_connect — Master Plan

> **Status:** Phase 2 in progress — T-201a, T-202, T-203, T-215a, T-216a, T-204a, T-204b, T-205a, T-205b, T-206a done; T-206b (central: system devices, connection events) in review; ADR-0008/0009 approved
> **Next action:** review and merge T-206b; then T-207 (see docs/STATUS.md)
> **Last updated:** 2026-12-10 — G1 approved; §2 matrix updated (D-15)

A free, complete Bluetooth Low Energy (BLE) plugin for Flutter, with central and peripheral roles.
Android and iOS come first. macOS, Web, Windows and Linux follow once mobile is stable.

---

## 0. Plan at a glance

### Stage 1 — Mobile: Android + iOS

| # | Phase | Result | Publishes | Rough size* |
|---|---|---|---|---|
| 0 | Setup and spikes | Repo, CI, AI rules, risky assumptions tested | — | 1 wk |
| 1 | Specs | Full API and behaviour written down and approved | — | 1–2 wk |
| 2 | Pure-Dart core | Public API, core logic, fake backend, shared test suite, example UI in demo mode | — | 2–3 wk |
| 3 | Test bench | Independent BLE test device, automated | — | 1–2 wk |
| 4 | Central essentials | Scan, connect, read, write, notify on both platforms | `1.0.0-alpha.1` | 3–4 wk |
| 5 | Central advanced | Reconnect, pairing, PHY, background, L2CAP | `1.0.0-alpha.2` | 2–3 wk |
| 6 | Peripheral role | GATT server and advertising | `1.0.0-alpha.3` | 2–3 wk |
| 7 | Feature complete | Example app, docs and cookbook finished; API frozen | `1.0.0-beta.1` | 2 wk |
| 8 | Hardening | Full test matrix, soak tests, audits | `1.0.0-rc.1` | 2–3 wk |
| 9 | Stable | Mobile is complete and stable | **`1.0.0`** | 2 wk (mostly waiting) |

### Stage 2 — More platforms (starts after `1.0.0`)

| # | Phase | Publishes | Rough size* |
|---|---|---|---|
| 10 | macOS | `1.1.0` | 1–2 wk |
| 11 | Web | `1.2.0` | 1–2 wk |
| 12 | Windows | `1.3.0` | 2–3 wk |
| 13 | Linux | `1.4.0` | 2 wk |

### Stage 3 — Showcase app (needs only `1.0.0`; can run alongside Stage 2)

| # | Phase | Result | Rough size* |
|---|---|---|---|
| 14 | Showcase app | Free app on the Play Store, built on the published plugin | 5–7 wk |

\* Rough guesses for part-time work with AI doing the coding. Real-device testing is the bottleneck, not typing.
First pre-release: about 2–3 months in. Stable `1.0.0`: about 4–6 months in.

---

## 1. The six rules

1. **Mobile first.** Android and iOS are built and made stable before any other platform is started.
2. **Pre-release early, stable when complete.** Each verified slice goes to pub.dev as a pre-release (`alpha`, then `beta`, then `rc`). Stable `1.0.0` ships only when every feature in §2 works, is tested and is documented on both platforms.
3. **Free for everyone.** BSD-3-Clause. No paid tiers, no telemetry, minimal dependencies. Solo developers and enterprises use the same package.
4. **AI builds, a human approves.** AI agents write specs, tests, code and docs. You approve the API, sign off real-device results, and approve every publish.
5. **Tests before code.** Every feature starts as a written spec plus failing tests.
6. **Original code only.** Designed from official platform documentation. Other plugins are used for feature checklists and issue-tracker lessons, never for code.

---

## 2. Scope

### `1.0.0` — everything below, on Android and iOS

**Central role (connect to and control devices)**
- Adapter state, capabilities, permission check and request.
- Scanning: filters (service UUID, name, manufacturer data, service data, address), scan modes, legacy and extended advertising, background scanning, scan-throttle guard.
- Connections: timeouts, many devices at once, auto-reconnect policies, connection priority, PHY (2M / Coded), MTU, RSSI.
- GATT client: services (including included services), characteristics, descriptors, read, write with and without response, long and reliable writes, notify, indicate, services-changed handling.
- Bonding and pairing, bonded and system-connected devices.
- L2CAP channels (high-throughput streams).
- Background operation and state restoration.
- Accessory pairing UI: Android Companion Device Manager, iOS AccessorySetupKit.

**Peripheral role (act as a device)**
- GATT server: services, characteristics, descriptors, read and write requests, notify and indicate, subscriber tracking.
- Advertising: legacy, scan response, extended, periodic, multiple advertising sets.
- L2CAP channel publishing, connection events.

**Reliability layer (pure Dart, shared by all platforms)**
- Per-device operation queue, timeouts, retry policies, reconnect with backoff.
- MTU-aware chunked writes with flow control ("send commands" of any size).
- Typed, sealed error hierarchy. Structured log stream.

**Helpers (pure Dart, tree-shaken when unused)**
- UUID utilities with Bluetooth SIG assigned names.
- Advertisement parser. Beacon parsers: iBeacon, Eddystone, AltBeacon.
- Codecs for standard profiles: Battery, Device Information, Heart Rate, Environmental Sensing, and others.
- Byte reader/writer for building command payloads.

**Developer kit**
- `one_ble_connect_testing`: fake backend and scripted virtual devices, so users unit-test their BLE code without hardware.
- Example app that exercises every public API.
- Full docs, cookbook, migration guides.

### After `1.0.0` — the same features on more platforms

macOS (`1.1.0`), Web (`1.2.0`), Windows (`1.3.0`), Linux (`1.4.0`), each as far as the platform allows.
The API is designed for all six platforms in Phase 1, so adding them later needs no breaking change.

### Out of scope (stated in the README)

| Not included | Why |
|---|---|
| Bluetooth Classic (SPP, A2DP) | Not BLE. |
| Bluetooth Mesh | Not exposed by OS BLE APIs; a full protocol stack of its own. |
| LE Audio / Auracast | Not available to normal apps through BLE APIs. |
| Firmware-update protocols (Nordic DFU, MCUmgr) | Vendor protocols. Add-on package later, built on `writeLarge`. |
| iBeacon ranging on iOS | iOS hides iBeacon packets from BLE scans; needs CoreLocation. Add-on later. |
| Channel Sounding | Too new and uneven across platforms. Revisit later. |

New ideas during development go to a backlog. The `1.0.0` scope is frozen at the end of Phase 1.

### Platform matrix (draft — each cell is confirmed against official docs before that platform is built)

Legend: ✅ supported · ⚠️ API n+ works from Android API level n (below: `BleNotSupported`) · ⚠️ differs available, but the platform changes the behaviour · ⚠️ limited by the platform · ❌ impossible on the platform. Android and iOS columns confirmed in Phase 1 (`docs/spec/platform/*.md`); the others are still drafts.

| Feature | Android | iOS | macOS | Web | Windows | Linux |
|---|---|---|---|---|---|---|
| **Ships in** | **1.0.0** | **1.0.0** | 1.1.0 | 1.2.0 | 1.3.0 | 1.4.0 |
| Adapter state, permissions | ✅ (no toggle on 33+) | ✅ | ✅ | ⚠️ | ✅ | ✅ |
| Scan with filters | ✅ | ⚠️ no address filter; non-UUID filters in Dart | ✅ | ⚠️ via device picker | ✅ | ✅ |
| Extended-advertising scan | ⚠️ API 26+ | ⚠️ automatic | ⚠️ automatic | ❌ | ✅ | ⚠️ |
| Background scan | ⚠️ API 26+ / differs | ⚠️ needs UUID filter | ⚠️ | ❌ | — | — |
| Connect, multi-device, auto-reconnect | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Read, write, notify, indicate, descriptors | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| Reliable write | ✅ | ❌ | ❌ | ❌ | ✅ | ⚠️ |
| MTU request | ⚠️ differs (34+: 517 once) | ⚠️ read-only | ⚠️ read-only | ❌ | ⚠️ read-only | ⚠️ read-only |
| Connection RSSI | ✅ | ✅ | ✅ | ❌ | ❌ | ⚠️ |
| Bonding / pairing | ⚠️ differs (OS pairing UI; remove bond 36+ with CDM) | ⚠️ OS-driven | ⚠️ OS-driven | ❌ | ✅ | ✅ |
| Connection priority, PHY | ✅ priority / ⚠️ API 26+ PHY | ❌ (central; peripheral latency hint only, post-1.0) | ❌ | ❌ | ⚠️ | ⚠️ |
| Bonded / system devices | ✅ | ⚠️ system-connected + known only | ✅ | ⚠️ | ✅ | ✅ |
| L2CAP channels | ⚠️ API 29+ | ✅ | ✅ | ❌ | ❌ | ⚠️ |
| Background + state restoration | ⚠️ differs (foreground service, no OS restoration) | ✅ | — | ❌ | — | — |
| Accessory pairing UI | ⚠️ API 26+ | ✅ iOS 18+ | ❌ | ❌ | ❌ | ❌ |
| Peripheral: GATT server | ✅ | ✅ | ✅ | ❌ | ✅ | ✅ |
| Peripheral: advertising | ✅ (hardware-dependent) | ⚠️ name + UUIDs | ⚠️ name + UUIDs | ❌ | ✅ | ✅ |
| Peripheral: connection events | ✅ | ❌ | — | — | — | — |
| Extended / periodic advertising, sets | ⚠️ API 26+ / hardware | ❌ | ❌ | ❌ | ⚠️ | ⚠️ |

"Fully implemented" for a ❌ or ⚠️ cell means: the call throws a typed `BleNotSupported`, the limit is documented, and `capabilities` reports it at runtime. No silent no-ops.

---

## 3. Architecture

```
one_ble_connect/                          repo root (Dart pub workspace)
├─ CLAUDE.md                              rules and commands for AI agents
├─ PLAN.md                                this file
├─ packages/
│  ├─ one_ble_connect/                    public API + core logic  ← what apps import
│  │  └─ example/                         example app (shown on pub.dev) + integration tests
│  ├─ one_ble_connect_platform_interface/
│  ├─ one_ble_connect_android/            Kotlin
│  ├─ one_ble_connect_darwin/             Swift — iOS now, macOS switched on in Stage 2
│  ├─ one_ble_connect_testing/            fake backend + virtual devices
│  ├─ conformance/                        shared behaviour test suite (internal, not published)
│  ├─ one_ble_connect_web/                (Stage 2) Dart JS-interop over Web Bluetooth
│  ├─ one_ble_connect_windows/            (Stage 2) C++/WinRT
│  └─ one_ble_connect_linux/              (Stage 2) Dart over BlueZ (D-Bus)
├─ test_bench/                            independent BLE test peer (Python + Bumble)
├─ tool/                                  verify script, codegen, release checks
└─ docs/
   ├─ spec/                               api.md, behavior.md, platform/*.md  ← source of truth
   ├─ adr/                                decision records, one page each
   ├─ tasks/                              one file per work package
   └─ STATUS.md                           feature × platform × test board
```

**Layers**

1. **Platform layer** — thin, 1:1 with native calls. No logic.
2. **Core layer** (pure Dart) — queue, timeouts, retries, reconnect, chunking, error mapping, logging. All logic lives here so it is written and tested once, and every later platform gets it for free.
3. **Public API** — `BleCentral`, `BlePeripheral`, sessions, models.
4. **Helpers** — parsers and codecs.

**Technology choices**

| Area | Choice |
|---|---|
| Baseline | Flutter 3.44 / Dart 3.12 (installed). Minimum OS versions follow Flutter stable, fixed in an ADR. |
| Plugin type | Federated: each platform is its own package, so new platforms are added without touching mobile code. |
| Native bridge | Pigeon (generated, type-safe) for Android and Apple; Windows too in Stage 2. |
| Workspace | Dart pub workspaces. |
| Apple packaging | Swift Package Manager and CocoaPods. |
| Dependencies | `plugin_platform_interface` and `meta` only. Anything else needs an ADR. |
| Async | Plain Dart `Future` and `Stream`. |

---

## 4. How AI builds it

**Principle: the repo is the AI's memory.** Every AI session starts with no memory of the last one, so everything it needs lives in files.

### Files the AI works from

| File | Purpose |
|---|---|
| `CLAUDE.md` (+ `AGENTS.md` pointer) | Project rules, architecture map, commands, definition of done. |
| `docs/spec/api.md` | Every public class, method, stream and error. |
| `docs/spec/behavior.md` | Cross-platform contract: ordering, timeouts, cancellation, what happens on disconnect. |
| `docs/spec/platform/<name>.md` | How each API maps to native calls, with quirks and links to official docs. |
| `docs/adr/` | Why each decision was made. |
| `docs/tasks/T-xxx.md` | One work package: goal, spec links, acceptance tests, verify command. |
| `docs/STATUS.md` | Progress board. The AI reads it first and updates it last. |
| `tool/verify` | One command: format, analyze, codegen up to date, all unit tests, example builds. |

### The loop for every task (one task = one branch = one pull request)

1. AI reads the task file and the linked spec sections.
2. AI writes the tests first, from the task's acceptance criteria.
3. AI implements until `tool/verify` passes.
4. AI updates docs, example app, CHANGELOG and `STATUS.md`.
5. A **fresh** AI session reviews the pull request against the spec and the rules.
6. Merge when CI is green, the fresh review is clean and, for native changes, the automated tests have passed on the Android emulator (with the Bumble peer where BLE is involved) and the iOS code is at least built and unit-tested (the iOS simulator has no Bluetooth). Real-phone runs and manual device checks are collected in `docs/STATUS.md` and run in one batch before each pre-release gate (G2/G3).

### Rules for the AI (written into `CLAUDE.md`)

- Build from the spec and official platform docs only. Never open, fetch or paraphrase another BLE plugin's source.
- No public API change without changing the spec first. Spec changes after Phase 1 need an ADR and your approval. After `1.0.0-beta.1` the API is frozen.
- No new dependency without an ADR.
- Never weaken, skip or delete a test to make it pass.
- Say plainly what was not verified on real hardware. "Compiles" is not "works".
- Keep pull requests small (target under ~500 changed lines, generated code excluded).

### Human gates

| Gate | When | You decide |
|---|---|---|
| G1 | End of Phase 1 | Approve the API and behaviour spec. |
| G2 | Before every pre-release | Sign off the real-device checklist and approve the publish. |
| G3 | Before every stable release | Approve the stable checklist. |

Always human: approving a publish to pub.dev, Play Console, buying hardware, accounts and credentials.

### Parallel work

From Phase 4 on, the Android half and the iOS half of each phase do not depend on each other. Separate AI sessions can work on both at once in separate git worktrees.

---

## 5. How it is tested

| Layer | What it checks | Runs on | Run by |
|---|---|---|---|
| L1 Dart unit tests | Core logic, parsers, codecs, against the fake backend | Any machine, CI | AI, CI |
| L2 Conformance suite | One shared set of behaviour scenarios, run against the fake backend **and** every real platform | CI + devices | AI, CI |
| L3 Native unit tests | Kotlin (JUnit) and Swift (XCTest) with OS Bluetooth classes wrapped and mocked | CI | AI, CI |
| L4 Example app tests | Widget tests; builds for Android and iOS | CI | AI, CI |
| L5 Emulator end-to-end | Android emulator talking to a virtual BLE device | CI | AI, CI |
| L6 Real-device end-to-end | `integration_test` on physical phones against the independent test peer | Test bench | AI runs it, you sign off |
| L7 Manual checklist | Pairing dialogs, permission prompts, background, real commercial devices | Devices | You |
| L8 Soak and performance | 1,000 connect cycles, 1-hour notify stream, throughput, memory | Devices | AI runs it, you review |

Each Stage 2 platform joins the same layers when it is built.

**Why the conformance suite matters:** each platform is written separately. One shared suite is what forces them to behave the same — Android and iOS now, the other four later.

**The independent test peer:** scripts on Bumble (Google's open-source Python Bluetooth stack). It plays a peripheral with a known "conformance service" and a scripted central. It is not built with our plugin, so a bug in our code cannot hide a matching bug in the test device.
- In CI it attaches to the Android emulator's virtual radio.
- On the bench it uses a USB Bluetooth dongle and a real radio.
- Fallback if the dongle route fails on macOS: ESP32 firmware with the same service.

**Targets**
- Core layer line coverage ≥ 90%.
- Every public API covered by at least one conformance scenario.
- Every `STATUS.md` cell for a shipped platform is green or marked "not supported by platform".

---

## 6. Phases

## Stage 1 — Mobile: Android + iOS

### Phase 0 — Setup and spikes
1. Confirm the package name on pub.dev. Pick a backup name. Confirm the license.
2. `git init`, GitHub repo, branch protection.
3. Workspace skeleton: main package, platform interface, Android, Darwin (iOS), testing, conformance. Pigeon, strict lints, `tool/verify`.
4. CI on GitHub Actions: Linux and macOS runners.
5. Write `CLAUDE.md`, the task template and an empty `STATUS.md`.
6. Install a current Python for the test bench (system Python is 3.9.6).
7. Spikes (throwaway code, one or two days each):
   - a. Native round trip on Android and iOS (one call, one event stream).
   - b. Bumble virtual device ↔ Android emulator, running in CI.
   - c. Bumble on a USB dongle on the Mac ↔ a real phone.

**Done when:** the empty plugin builds for Android and iOS in CI, and each spike result is recorded as an ADR.

### Phase 1 — Specs
1. Capability study, in depth, for Android and iOS: map every feature in §2 to the official native API. Record the limits.
2. Paper study of macOS, Web, Windows and Linux: note their limits, so the API will not need a breaking change when they are added.
3. Write `api.md`: every class, method, stream and error.
4. Write `behavior.md`: the cross-platform contract.
5. List the conformance scenarios. Fill in `STATUS.md`.
6. Break Phases 2–9 into task files.

**Done when:** you approve the spec (gate G1). The `1.0.0` scope is frozen. — **G1 approved 2026-12-10.**

### Phase 2 — Pure-Dart core (no hardware needed)
1. Platform interface and Pigeon schemas.
2. Public API and core layer.
3. Fake backend and scripted virtual devices (`one_ble_connect_testing`).
4. Conformance suite, green against the fake backend.
5. Helpers: UUIDs, advertisement parser, beacons, profile codecs.
6. Example app UI running in **demo mode** on the fake backend.

**Done when:** core coverage ≥ 90%, conformance is green on the fake, and every example screen works in demo mode on Android and iOS.

### Phase 3 — Test bench
1. Bumble conformance peer: peripheral role and scripted central role.
2. Emulator harness in CI (L5).
3. Real-radio harness on the Mac (L6). Manual checklist template (L7).

**Done when:** three deliberately injected bugs are all caught by the bench. The tests are proven to fail when they should.

### Phase 4 — Central essentials → `1.0.0-alpha.1`
On Android and iOS:
1. Permissions and adapter state.
2. Scanning with filters and scan modes. Scan-throttle guard on Android.
3. Connect, disconnect, connection state, several devices at once.
4. GATT client: discover, read, write with and without response, notify, indicate, descriptors.
5. MTU (request on Android, read on iOS), RSSI, large writes with flow control.
6. Native unit tests. Swift Package Manager and CocoaPods packaging, privacy manifest.
7. Example app: scanner and device explorer on real devices.
8. Create the verified publisher. Publish by hand (the first publish claims the package name). Then turn on tag-triggered publishing.

**Done when:** the essentials scenarios pass on the emulator, two Android phones and an iPhone, and the pre-release checklist in §7 passes (gate G2).

### Phase 5 — Central advanced → `1.0.0-alpha.2`
1. Auto-reconnect policies with backoff.
2. Bonding and pairing. Bonded and system-connected devices.
3. Connection priority and PHY (Android). Extended-advertising scan. Reliable writes (Android). Services-changed handling.
4. Background: background scan and foreground-service support on Android; background modes and state restoration on iOS.
5. L2CAP channels.
6. Accessory pairing UI: Companion Device Manager (Android), AccessorySetupKit (iOS 18+).

**Done when:** the advanced scenarios pass on real devices and the pre-release checklist passes (gate G2).

### Phase 6 — Peripheral role → `1.0.0-alpha.3`
1. GATT server: services, characteristics, descriptors, read and write requests, notify and indicate, subscriber tracking.
2. Advertising: legacy and scan response on both platforms; extended, periodic and multiple sets on Android.
3. L2CAP publishing and connection events.
4. Example app: peripheral simulator. Phone-to-phone test, one phone as the device and the other as the controller.

**Done when:** the peripheral scenarios pass against the independent test central and phone-to-phone, and the pre-release checklist passes (gate G2).

### Phase 7 — Feature complete → `1.0.0-beta.1`
1. Example app: every public API is reachable from the UI.
2. README, Android and iOS setup guides, troubleshooting guide.
3. Cookbook of 20+ recipes, each compiled in CI so it cannot go stale.
4. dartdoc on 100% of the public API.
5. Migration guides from flutter_blue_plus, flutter_reactive_ble and universal_ble.
6. A compact guide for AI coding assistants that use the plugin.
7. API review: a last naming and consistency pass. This is the final chance for breaking changes.

**Done when:** a fresh AI session and a human each go from the README alone to a working scanner app in under 15 minutes. **The API is frozen from this version on.**

### Phase 8 — Hardening → `1.0.0-rc.1`
1. Full conformance matrix on real hardware: several Android versions and vendors, at least one iPhone. Soak and performance tests. Fix everything found.
2. Interop round with at least five real commercial BLE products.
3. Triage every report from pre-release users.
4. Audits:
   - Originality: API comparison plus a duplicate-code scan against the BSD/MIT-licensed reference plugins.
   - Security review.
   - License and NOTICE check.
5. `pana` full score and a clean publish dry-run on all 5 packages.

**Done when:** there are zero open critical or major bugs.

### Phase 9 — Stable → `1.0.0`
1. Release-candidate period: two weeks on the latest `rc` with no new critical or major bug. A fix means a new `rc` and the two weeks restart.
2. Publish `1.0.0`. Tag it, write the GitHub release, announce it.
3. From here: semantic versioning, patch releases for fixes, deprecate before removing.

**Done when:** the stable checklist in §7 is 100% and you approve (gate G3).

## Stage 2 — More platforms (starts after `1.0.0`)

**Rules for every Stage 2 phase**
- Mobile bug fixes always take priority over new-platform work.
- Same method as mobile: in-depth capability study, task files, tests first, conformance suite on real hardware.
- Each platform ships first as `1.x.0-beta.N`, then as stable `1.x.0`. Apps on a stable version are not affected by these pre-releases.
- No breaking change to the public API. What a platform cannot do is reported through `BleNotSupported` and `capabilities`.
- Order: macOS and Web first because they need no new hardware (the Mac and Chrome). The order can change.

### Phase 10 — macOS → `1.1.0`
1. Switch on macOS in the shared Swift package (same CoreBluetooth code as iOS).
2. Handle the macOS differences: sandbox entitlement, iOS-only features.
3. Example app on macOS.

**Done when:** conformance is green on the Mac (gates G2, G3).

### Phase 11 — Web → `1.2.0`
1. Device picker flow, GATT client, notifications.
2. Unit tests against a mocked `navigator.bluetooth`. Evaluate Chrome's Bluetooth emulation for automated runs.

**Done when:** the supported subset of conformance is green in Chrome (gates G2, G3).

### Phase 12 — Windows (C++/WinRT) → `1.3.0`
1. Central: advertisement watcher, connections, GATT, pairing.
2. Peripheral: GATT service provider and advertisement publisher.
3. GoogleTest unit tests. Windows runner added to CI.

**Done when:** conformance is green on a real Windows PC (gates G2, G3).

### Phase 13 — Linux (BlueZ over D-Bus) → `1.4.0`
1. Central: adapter, devices, GATT, pairing agent.
2. Peripheral: GATT application and advertising manager.
3. Unit tests against a mocked D-Bus.

**Done when:** conformance is green on a real Linux machine (gates G2, G3).

## Stage 3 — Showcase app

### Phase 14 — Showcase app
See §8.

---

## 7. Releases

### Version ladder

| Version | Meaning | Promise to users |
|---|---|---|
| `1.0.0-alpha.N` | Feature slices are landing | The API may change between alphas. Every change is in the CHANGELOG. |
| `1.0.0-beta.N` | All mobile features are in | The API is frozen. It changes only to fix a real problem. |
| `1.0.0-rc.N` | Release candidate | Bug fixes only. |
| `1.0.0` | Stable on Android and iOS | Semantic versioning from here on. |
| `1.x.0-beta.N` → `1.x.0` | A new platform (Stage 2) | No breaking change for existing users. |

The labels are `alpha`, `beta`, `rc` because pub sorts pre-release labels alphabetically. `dev` would sort **after** `beta` and put versions in the wrong order.

### Pre-release checklist (every `alpha`, `beta` and `rc`)

- [ ] The slice's conformance scenarios pass on the emulator, two Android phones and an iPhone.
- [ ] No known critical bug in what the pre-release contains.
- [ ] `tool/verify` and CI are green. The publish dry-run is clean.
- [ ] CHANGELOG lists what is new, what changed and the known limits.
- [ ] README states the stage and what may still change.
- [ ] Docs and the example app cover the slice.
- [ ] Duplicate-code scan against the BSD/MIT-licensed reference plugins is clean.
- [ ] You approve (gate G2).

### Stable checklist (`1.0.0`)

- [ ] Every Android and iOS cell in `STATUS.md` is green or documented as not supported by the platform.
- [ ] Conformance suite green on real hardware: several Android versions and vendors, at least one iPhone.
- [ ] Core coverage ≥ 90%. Zero analyzer warnings. Zero open critical or major bugs.
- [ ] Soak tests pass.
- [ ] 100% of the public API has dartdoc. README, setup guides, cookbook and migration guides are complete.
- [ ] Example app exercises every public API on both platforms.
- [ ] `pana` full score and a clean publish dry-run for all 5 packages.
- [ ] Originality audit, security review and license check are done.
- [ ] Two weeks on the latest `rc` with no new critical or major bug.
- [ ] You approve (gate G3).

Later stable versions (`1.1.0` and up) use the same checklist for the platform they add.

### How publishing works

1. `1.0.0-alpha.1` is published by hand, in dependency order. pub.dev requires the first version of each package to be manual, and this is what claims the package name:
   `platform_interface` → `android`, `darwin` → `one_ble_connect` → `testing`.
2. After that, releases publish automatically from a git tag (GitHub Actions).
3. All packages share one version number.
4. Stage 2 adds three packages (`web`, `windows`, `linux`); each has its own manual first publish.

Published versions are permanent: a version can be retracted but never deleted. That is why even an alpha has a checklist.

---

## 8. Showcase app (Play Store)

**Start:** after `1.0.0`. It needs only the Android release, so it can run alongside Stage 2. Work may begin during the beta, which tests the API in a real app before `1.0.0` locks it, but the app ships to the Play Store only on a stable version.

It depends only on the **published** pub.dev version, so it proves the package works the way any outside developer gets it. Separate repo.

**Principles:** free, no ads, no tracking, open source.

### Features

1. **Scanner** — filters, RSSI sorting and graph, decoded advertisements, beacon detection.
2. **Device explorer** — connect, browse services with standard names, read, write (hex, text, numbers), subscribe with a live log, MTU / PHY / priority controls, bonding.
3. **Command console** — send commands, save and replay command sequences (macros).
4. **Peripheral simulator** — build a GATT server from templates (Heart Rate, Battery, custom), advertise, watch incoming requests.
5. **Logger** — timestamped log with export and share.
6. **Benchmark** — throughput and latency tests, L2CAP test.
7. **Demo mode** — simulated devices, so the app works with no hardware. Also lets Play reviewers test it.
8. **"Built with one_ble_connect"** — links and code snippets for each feature.

### Steps

1. Product spec and design: name, branding, screens.
2. Build it with the same AI loop as the plugin (§4): spec, tests first, review.
3. Tests: unit, widget, integration. Accessibility and tablet layouts.
4. Play Console setup: developer account (US$25 one-time), privacy policy, Data safety form, Bluetooth and foreground-service permission declarations, content rating, store listing assets.
5. Testing tracks: internal → closed. A personal account created after 13 Nov 2023 must run a closed test with at least 12 opted-in testers for 14 continuous days before it can apply for production. Organization accounts are exempt. Start recruiting testers during Phase 8.
6. Production with a staged rollout. Watch Android vitals. Bugs found feed back into plugin patch releases.

Later, optional: iOS App Store, then desktop and web builds as Stage 2 platforms land.

---

## 9. What is needed from you

### Hardware

| Item | For | Needed from |
|---|---|---|
| Apple-silicon Mac | Build host, test bench | Have |
| Android phones ×2, different brands (1 minimum) | Android testing | Phase 0 |
| iPhone ×1 | iOS testing (no BLE in the simulator) | Phase 0 |
| USB Bluetooth dongle ×1 (ESP32 board as fallback) | Independent test peer | Phase 0 |
| A few commercial BLE products | Interop round | Phase 8 |
| Windows 10/11 PC with Bluetooth | Windows testing | Phase 12 |
| Linux machine with Bluetooth (a Raspberry Pi works) | Linux testing | Phase 13 |

### Accounts

- GitHub: the `l2techlabs` organization (exists; membership confirmed 2026-12-10).
- pub.dev (Google account) plus an l2techlabs domain for the verified publisher — before Phase 4 ends.
- Google Play Console (US$25 one-time) — only for Phase 14.
- Apple Developer Program is **not** needed for the plugin. A free Apple ID can run test builds on your own iPhone.

### Decisions (defaults already chosen — change them in Phase 0)

| Decision | Default | Note |
|---|---|---|
| License | BSD-3-Clause | Apache-2.0 if you want an explicit patent grant. |
| Package name | `one_ble_connect` | Claimed by the first pre-release. Check it now. |
| Meaning of `1.0.0` | Android + iOS complete and stable | Other platforms arrive as `1.1.0` – `1.4.0`. |
| Pre-release labels | `alpha` → `beta` → `rc` | Sort correctly on pub.dev. |
| Stage 2 order | macOS, Web, Windows, Linux | First two need no new hardware. |
| Versioning | All packages share one version number | Simple for users and for automation. |
| GitHub repo | `l2techlabs/one_ble_connect` | Owned by the `l2techlabs` organization. Decided 2026-12-10. |
| Org id | `com.l2techlabs` | Android namespace and iOS bundle prefix. Assumes the domain is l2techlabs.com; change it if your domain differs. |
| Copyright holder | `l2techlabs` | Confirm the exact spelling for LICENSE. |
| Repo visibility | Public from the start | Pre-releases are public anyway, and public repos get free CI on hosted runners. |
| Showcase app repo | Separate | So it consumes the plugin like any outside user. |

---

## 10. Risks

| Risk | Mitigation |
|---|---|
| Pre-release users hit breaking changes. | Alphas are labelled "API may change". Every change is in the CHANGELOG. The API freezes at the beta. |
| The API is locked at `1.0.0` before desktop and web exist. | Paper study of all six platforms in Phase 1. Platform limits surface through `BleNotSupported` and `capabilities`, not API changes. |
| The pub.dev name is taken before the first pre-release. | Check in Phase 0. Keep a backup name. `1.0.0-alpha.1` claims it. |
| AI writes native code that looks right but is wrong. | Spec first, tests first, independent test peer, fresh-session review, real-device gates. |
| AI reproduces code it memorised from existing plugins. | Clean-room rule, duplicate-code scan before every publish, full audit before stable. |
| New Android / iOS versions land during development. | Pin the toolchain. Re-run the full matrix on the latest OS versions in Phase 8. |
| Scope creep ("all possibilities"). | Scope frozen at G1. New ideas go to the backlog. |
| Stage 2 work destabilises mobile. | Platforms are separate packages. The mobile conformance suite runs on every change. Mobile fixes take priority. |
| Maintenance load for a solo maintainer. | Issue templates, the conformance suite makes community pull requests safe to accept, optional sponsorship. |

---

## Appendix A — API sketch (illustrative; the real spec is written in Phase 1)

```dart
final central = BleCentral.instance;

// Adapter + permissions in one call.
final ready = await central.prepare(); // ready / permissionDenied / poweredOff / unsupported

// Scanning.
final results = central.scan(
  filter: ScanFilter(services: [BleUuid.short(0x180D)]),
  timeout: const Duration(seconds: 10),
);

// A session owns the device's operation queue.
final session = await central.connect(
  deviceId,
  options: ConnectOptions(
    timeout: const Duration(seconds: 15),
    reconnect: ReconnectPolicy.backoff(maxAttempts: 5),
  ),
);

final gatt = await session.discover();
final hr = gatt.characteristic(service: BleUuid.short(0x180D), id: BleUuid.short(0x2A37));

session.subscribe(hr).listen(onHeartRate);
await session.write(hr, bytes, mode: WriteMode.withResponse);  // queued, timed out, typed errors
await session.writeLarge(otaChar, firmwareBytes);              // chunks by MTU with flow control

// Peripheral role.
final peripheral = BlePeripheral.instance;
await peripheral.addService(myService);
await peripheral.advertise(AdvertiseData(name: 'Sensor', services: [myService.uuid]));
peripheral.writeRequests.listen((req) => req.respond(success: true));
await peripheral.notify(myChar, value);
```

Errors: `sealed class BleException` → `BleTimeout`, `BlePermissionDenied`, `BleDisconnected`, `BleGattError`, `BleNotSupported`, …

## Appendix B — Task file template

```markdown
# T-042 · Android · Scan with filters
Phase: 4 · Depends on: T-040 · Status: todo

Spec: docs/spec/api.md#scanning · docs/spec/platform/android.md#scanning
Goal: one sentence.

Acceptance (tests that must pass)
- [ ] conformance: scan.* scenarios green on the emulator bench
- [ ] native unit tests: scan filter mapping

Out of scope: background scanning (Phase 5)
Verify: tool/verify && tool/bench android-emulator scan
Device check (human): checklist items A-12 … A-15
```

## Appendix C — Conformance test peer

**As a peripheral** it exposes one service with:
- a static read value (known bytes);
- a read/write echo characteristic;
- a 512-byte value for long reads and writes;
- a write-without-response sink with a counter (flow control, throughput);
- a notify counter with configurable rate, and an indicate characteristic;
- an encrypted characteristic that requires bonding;
- readable and writable descriptors;
- a control point: disconnect now, reject with a chosen error, delay a response, change the service list, restart advertising with different data;
- an L2CAP echo server.

**As a central** it runs scripts against our peripheral role: scan and check the advertisement, connect, discover, read, write, subscribe, check notifications, pair, open L2CAP.
