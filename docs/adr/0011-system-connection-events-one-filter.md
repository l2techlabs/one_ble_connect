# ADR-0011 · systemConnectionEvents: one filter at a time; Android ignores services

Status: accepted (maintainer, 2026-12-10) · Task: T-206b · PR #25

## Context
iOS allows a single `registerForConnectionEvents` registration per manager, and events carry only the
peer id. Overlapping calls with different filters would need a combined native filter, so a listener
filtering by service UUID would receive events for devices matched by other calls (a silently
dishonoured filter). Android reports connection events only for Companion-Device-Manager-associated
devices and cannot filter by service.

## Decision
1. **One filter at a time (behavior.md B-CN-11).** Calls with the same filter (same services set and
   ids set) share one native registration. A call with a different filter while one is active fails
   with `BleInvalidState` (error event, then close, no native call). A call with neither services nor
   ids fails with `BleInvalidArgument`.
2. **H-5 extension (api.md §0 rule 6).** On Android `systemConnectionEvents(services)` is ignored
   (platform-scoped); only `ids` filter, and with no ids it reports every CDM-associated device.
3. Power-off ends the stream with `BlePoweredOff` (B-AD-3); the core stops the native registration
   best-effort.

## Consequences
Apps that need events for two unrelated filters must merge them into one call. No unexpected events
reach a listener. Revisit if a later platform supports several registrations.
