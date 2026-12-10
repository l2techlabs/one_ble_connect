# CLAUDE.md — one_ble_connect

Free, BSD-3-Clause BLE plugin for Flutter. **PLAN.md is the source of truth.** This file holds the working rules so a session can run from "Continue Stage 1" alone.

## Current mission: Stage 1 (Phases 0–9)
Android + iOS only, complete and stable, published as `1.0.0` with alpha/beta/rc pre-releases on the way.
No macOS, web, Windows or Linux code. Do not start Stage 2 or the showcase app. Stop when `1.0.0` is published.

## Start of every session
1. Read `docs/STATUS.md`, PLAN.md's status header, and the open task files in `docs/tasks/`.
2. Check them against reality: `git log`, open branches and PRs (`gh pr list`), and run `tool/verify`. Trust what runs over what a file claims; fix the files if they are wrong.
3. Check connected test devices: `adb devices -l`, `xcrun devicectl list devices`, USB dongle (`system_profiler SPUSBDataType`).
4. Tell the maintainer in a few lines where things stand and what you do next. Then start; don't wait unless at a stop point below.

## Task loop (PLAN.md §4) — one task = one branch = one PR
1. Read the task file and linked spec sections. 2. Write tests first. 3. Implement until `tool/verify` passes.
4. Update docs, example app, CHANGELOG, `docs/STATUS.md`, the task file, and PLAN.md's status header.
5. Review by a **fresh-context subagent**: give it the diff, the task file and the spec — not your reasoning. Fix findings.
6. Merge when: CI green, review clean, and for native changes the automated tests have passed on the Android emulator (with the Bumble peer where BLE is involved) and, for iOS, at least built (and unit-tested once XCTest runs in `tool/verify`; the iOS simulator has no Bluetooth). Real-phone runs and manual checks go to the lists in `docs/STATUS.md` and are done in one batch before each pre-release gate.
   (Maintainer, 2026-12-10: implement first without real devices; use emulator/simulator.)
Keep PRs under ~500 changed lines (generated code excluded). Update STATUS after **every merged task**, not just at session end: set the task header to `Status: done` and refresh the **Progress** line (tasks done / total, %). Honour pause points the maintainer sets in STATUS.
Agent worktrees: an agent works only on its own branch in its worktree; remove the worktree as soon as its branch is pushed; never check out or reset a branch that another worktree has checked out.
Keep going task to task and phase to phase. If blocked on the maintainer or hardware: note it in STATUS "Blocked", say once what you need, move to unblocked work. Batch requests for things only the maintainer can do (Xcode signing, permission/pairing dialogs, plugging in hardware).
Android and iOS halves of a phase may run in parallel in separate git worktrees.

## Status of the gates
- G1 approved 2026-12-10: spec in `docs/spec/` is the contract; API changes now need an ADR + approval.

## Stop and wait for the maintainer
- **G1** end of Phase 1: API on one screen (main classes/methods, one line each), decisions needed, where the full spec is.
- **G2** before every alpha/beta/rc: PLAN.md §7 pre-release checklist with evidence per item (what ran, which device, result) + manual checks as short numbered steps.
- **G3** before `1.0.0`: stable checklist the same way. The two-week rc period is real calendar time: record the start date in STATUS and stop.
- Any public API change after spec approval, any new dependency, any change to scope or phases. New feature ideas go to `docs/BACKLOG.md`, not into code.

## Only with explicit go-ahead, every time
- Publishing to pub.dev. **Pushing a version tag counts as publishing.** Prepare, run the dry run, wait.
- Installing tools system-wide; anything with accounts, credentials or money.
- (Approved 2026-12-10: repo created and first push. You may push branches, open PRs and merge your own when the merge conditions hold.)

## Hard rules
- **Clean room.** Never open, fetch, search for or paraphrase the source of another BLE plugin (flutter_blue_plus, flutter_reactive_ble, universal_ble, bluetooth_low_energy, or any other), and never reproduce their code from memory. Design only from official Android, Apple, Flutter, Dart and Pigeon docs. Two approved exceptions, done only as ADR-0006 describes: the automated duplicate-code scan (match locations only, never their code) and migration guides written from public API reference pages.
- **Never weaken, skip or delete a test to make it pass.** If a test is wrong, fix it in its own change with the reason.
- **"Compiles" is not "works".** Bluetooth does not exist in the iOS simulator. State plainly what ran on a real device and what did not.
- No public API change without changing `docs/spec/` first; after G1 that also needs an ADR and approval. API frozen from `1.0.0-beta.1`.
- Dependencies: `plugin_platform_interface` and `meta` only (plus dev tooling such as `pigeon`, lints, test). Anything else needs an ADR and approval.
- Spike code is throwaway and lives in `spikes/`, never in `packages/`.

## Layout and commands
- Dart pub workspace. Packages in `packages/`: `one_ble_connect` (public API + core, `example/`), `one_ble_connect_platform_interface`, `one_ble_connect_android` (Kotlin), `one_ble_connect_darwin` (Swift; iOS now, sources laid out for macOS later; SwiftPM + CocoaPods), `one_ble_connect_testing`, `conformance` (unpublished).
- `tool/verify` — the single check (format, analyze, codegen up to date, unit tests, example builds). CI runs the same script.
- `test_bench/` — Bumble test peer, Python pinned via `test_bench/mise.toml`, venv in `test_bench/.venv`.
- Specs `docs/spec/`, decisions `docs/adr/`, tasks `docs/tasks/T-xxx.md` (template `docs/tasks/TEMPLATE.md`), board `docs/STATUS.md`.
- Toolchain: Flutter 3.44.4 / Dart 3.12.2 (mise shims), Xcode 16.4, JDK 21, Android SDK `~/Library/Android/sdk`.
- Org id `com.l2techlabs`. Copyright holder `l2techlabs`. GitHub `l2techlabs/one_ble_connect` (git over SSH).
