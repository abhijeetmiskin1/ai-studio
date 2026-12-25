# Phase G.2 — 16 Subprocess and Protocol Reliability

Verified live 2026-12-11: source review of the Phase F.2 runner plus a **fresh run of
the candidate binary's own unit tests** (no rebuild; exact expected bundle).

## Source review — `NextGenSubprocessRunner` (`NextGenClient.swift:65-330`)

| Hardening | Evidence |
|---|---|
| Concurrent stdout/stderr draining **before** `waitUntilExit` | Two `drainHandle` readers on a concurrent queue joined by `DispatchGroup`, started at lines 210-234, wait at 261 — the PD-QA-009/QA-F1-001 deadlock pattern cannot recur |
| Bounded retained output | stdout cap 16 MB, stderr cap 2 MB (lines 66-67); overflow bytes are **read and discarded** (reader loop continues to EOF, lines 128-135) so a chatty child never blocks on a full pipe |
| Timeout | `DispatchSourceTimer` watchdog (236-258) → `terminateProcessTree`; floor 50 ms |
| Cancellation | `withTaskCancellationHandler` + lock-guarded state; cancel before launch throws `.cancelled` without spawning (161-166) |
| Process-group kill | Child `setpgid` to own group (207); TERM to group+pid, 250 ms grace poll, then KILL to group+pid (93-114) |
| Reaping / FD closure | `waitUntilExit()` always reached; parent write-ends closed immediately after launch so EOF is prompt (200-201); launch-failure path closes all four FDs (182-185) |
| Stderr secret redaction | `sanitizeStderr` → `PluginKeychainStore.redactSecrets`, 400-char cap (84-91) |
| Empty-response handling | SwiftStdio callers surface non-zero/empty as errors (SWIFT-12b); hub-side empty crash → `PROTOCOL_ERROR` (§08/§21) |

## Fresh test execution (this audit)

Command (exact candidate binary):
`native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/Contents/MacOS/AIStudio --unit-tests`

Result: **NATIVE SWIFT UNIT TESTS: 42/42 passed** (tail verified line-by-line:
SWIFT-12a…12r subprocess battery incl. 128 KB stderr-before-stdout repro, hung-child
timeout, FD-holding-child timeout, orphan reaping, Task cancellation, cap-overflow
without deadlock, 15× repeat race check). Reproduces G.1's claimed 42/42 on the live host.

## Live process behaviour observed

Candidate children throughout the audit: `studio_mcp.py` (72444), `shuttrr_mcp.py`
(72460) — stable, no accumulation, no orphan `nextgen_cli` processes observed in
repeated `ps` checks. Earlier sync/dispatch probes spawned fresh stdio servers that
exited cleanly (133–154 ms syncs).

## Verdict

Phase F.2 subprocess hardening: **PASS LIVE** (source + 42/42 fresh execution +
observed process hygiene). No leaked children, no deadlock recurrence.
