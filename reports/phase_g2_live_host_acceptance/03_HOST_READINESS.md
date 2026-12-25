# Phase G.2 — 03 Host Readiness

Independent live-host verification, 2026-12-11. Read-only; no environment repair attempted (§2).

## Host

| Item | Observed | Source |
|---|---|---|
| macOS | Darwin 25.3.0 (macOS 26.3) | Phase 0 |
| Architecture | arm64 | `file` on candidate executable |
| GUI / WindowServer | Available; candidate windows frontable and capturable throughout | repeated PID-verified captures |
| Desktop lock state | Unlocked during audit (owner unlocked; prior lock episodes in Layer 1 resolved by owner) | live interaction |
| Node / npx | Presence to be recorded in §14 probes; not installed by QA | §15 |
| Python runtimes | System python3 present; project `environments/math/bin/python` present (used by regression calc suite) | prior layers |

## Processes observed (no signals sent by QA)

| Role | PID | Path / identity | Started | State during audit |
|---|---|---|---|---|
| Owner app | 53468 | `~/Applications/AI Studio 1.5.34.app/.../AIStudio` | 2026-12-10 21:17:53 | Alive; children 53469 (`candidate/studio_mcp.py`), 53476 (`shuttrr_mcp.py`) |
| Candidate (Phase F.2) | 72436 | `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app/.../AIStudio` | 2026-12-10 21:51:38 | Alive whole audit; children 72444 (`candidate/studio_mcp.py`), 72460 (`shuttrr_mcp.py`), 72463 (third child) |
| Studio API | 1166 | `scripts/studio_api.py` listener `127.0.0.1:17802` | 2026-12-08 22:08:49 | Listening; `/` 200; `/api/v1/health` without token → unauthorized (auth enforced) |
| LM Studio | — | no process, no `:1234` listener at Phase 0 | — | **Not running at Phase 0.** UI contradiction unresolved → direct re-probe in step 10 (see §17) |

Both AIStudio windows share identical geometry (86,30, 1180×763). Process-name targeting
(`process "AIStudio"`) resolves to the owner PID 53468 — **unsafe**. All GUI work used
`(first application process whose unix id is 72436)` with frontmost verification by unix id,
owner hidden/restored reversibly per capture. No process was killed, quit, or signalled.

## Candidate launch posture

The exact Phase F.2 candidate was **already running** before QA began (21:51:38). QA did not
relaunch, restart, or quit it (§2 forbids force-termination; leave-as-found). "Startup" evidence
is therefore: process longevity without crash/restart, responsive window throughout the tour,
and no restart loop observed. A cold-start timing measurement would require quitting the
candidate — forbidden — so cold-start latency is **NOT RUN** (documented, not estimated).

## Database-write constraint (measured, governs all execution testing)

Candidate PID 72436 carries no `STUDIO_REGISTRY_DB` / `AI_STUDIO_DB` overrides. By
`resolve_db_path()` (`integrations/core/schema.py:17-26`) it resolves to the canonical
`registry/studio.db`. Therefore **any submit / tool execution through the running candidate
could write audit or job state into a protected database** and is forbidden under §2.

Consequences applied throughout this audit:

- Running-candidate GUI use = navigation and observation only. No Load, Submit, Generate,
  Start, Refresh, Run-audit, Install, Uninstall, tab-click, or settings-change actions pressed.
- All execution probes (gateway dispatch, approvals, rate limits, SQLite adversarial matrix)
  run against **isolated temporary DB copies** with both env vars redirected, following the
  regression runner's own isolation pattern.
- Protected hashes re-verified identical after GUI attribution (`9734a341…`, `58beee44…`,
  exe `915087ea…`); final re-verification at step 12 (§24).

## Privacy handling

One full-desktop capture contained owner personal data; it was **deleted unpublished**.
All filed evidence is candidate-window-region only (`-R86,30,1180,763`). Recurring dark
tooltip pills at the bottom edge of several captures ("Gemini"/"Claude") are hover/capture
artifacts, not candidate content, and are noted as artifacts wherever they appear.

## Host blockers expected (to be proven, not assumed)

| Dependency | Expected state | Classification path |
|---|---|---|
| LM Studio `:1234` | Down at Phase 0 → model load/inference BLOCKED | UI claims UP on API Server + Runtimes screens — contradiction; direct probe step 10 |
| Shuttrr daemon `:8484` | Likely down (MCP child process ≠ daemon) | Step 7/10 probe |
| Brave / GitHub credentials | Likely absent → honest BLOCKED | Presence-only checks step 9; values never read |
| Colab pairing | Requires signed-in Chrome tab | Observe only; never pair |
| Playwright Node/Chromium | Optional; not installed by QA | Browser stays honestly unwired unless already present |

No service was started, no dependency installed, no environment repaired (§2).
