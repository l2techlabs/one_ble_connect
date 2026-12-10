# ADR-0006 · Clean-room methods for the duplicate-code scan and migration guides

Status: accepted (maintainer, G1, 2026-12-10) · Tasks: T-416 and every gate, T-705a–c, T-804

## Context
The clean-room rule forbids opening, fetching, searching or paraphrasing another BLE plugin's source.
PLAN.md §7 still requires a duplicate-code scan against the BSD/MIT-licensed reference plugins before
every pre-release, and Phase 7 requires migration guides from flutter_blue_plus, flutter_reactive_ble
and universal_ble.

## Decision
1. **Duplicate-code scan.** A script (`tool/dupscan`, written in T-416's preparation) downloads the
   published BSD/MIT reference packages from pub.dev into a temporary directory outside the repo, runs
   a token-based clone detector over their sources and ours. The detector is configured (or its output
   filtered by the script before anything is shown) so that only **file, line range, match length and
   package name** for matches in our code are printed — never a code fragment. The AI never reads the
   detector's raw report or logs, only the filtered output, and never opens the downloaded files. The
   temporary directory is deleted after the run. Any match is reported to the maintainer and rewritten
   from the spec. Commercially licensed plugins are never downloaded.
2. **Migration guides.** Written only from those plugins' **public API reference pages** (dartdoc on
   pub.dev: class and method names, signatures, documented behaviour) — not READMEs, and never their
   source. Never expand "Implementation" sections or follow source links on those pages.
   Guides map their public calls to ours; no code from them is reproduced.

## Consequences
The clone detector is a dev tool, not a dependency (ADR-0004 unaffected); its choice is recorded in
the task that adds it. CLAUDE.md's clean-room rule points here for these two exceptions.
