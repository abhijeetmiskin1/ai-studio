# Phase G.2 — 01 Baseline and Integrity (initial, 2026-12-11)

Measured at audit start by independent QA (read-only commands only).

## Repository

- Path: `/Users/abhijeetmiskin/AppData/Ai studio`
- Branch: `main` — matches expected
- HEAD: `df112617da5d16e1fc96e7cad2eceb5709fe63aa` — matches expected baseline exactly
- Working tree: 100 entries (36 modified, 64 untracked). Phase F.2/G.1 work is
  uncommitted on top of HEAD. No QA mutations performed or planned.

## Candidate application

- Path: `native/AIStudio/build/AI Studio 1.7.0-phaseF2-subprocess-hardened.app`
- Executable SHA-256: `915087ead1baae23a9753df952635802ef03cc5f0a2301a85d0d004fc7940109`
  — matches expected exactly
- `file`: Mach-O 64-bit executable arm64
- `codesign --verify --deep --strict`: rc=0
- Bundle ID: `com.abhijeet.aistudio.native` — matches
- **DISCREPANCY (G2-BASE-001, minor):** `CFBundleShortVersionString` = `1.5.35`,
  `CFBundleVersion` = `1`, not `1.7.0`. The bundle folder/version naming says
  1.7.0; the plist does not. Does not block testing; recorded for the matrix.

## Protected databases (file hashes match expected exactly at start)

| Database | Expected SHA-256 | Observed at start | user_version | quick_check (ro) | Tables (WAL-aware) |
|---|---|---|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | identical | 16 | ok | 46 |
| `candidate/registry/studio.db` | `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` | identical | 0 | ok | 19 |

Note: file hashes are checkpoint-sensitive for WAL databases; logical pragmas
above are the stable identity. Both matched at start.

## Host / process state at start

- Owner app: PID 53468 (`~/Applications/AI Studio 1.5.34.app`), started
  2026-12-10 21:17:53, children `studio_mcp.py` (53469) + `shuttrr_mcp.py` (53476).
- Candidate: PID 72436 (Phase F.2 bundle), started 2026-12-10 21:51:38,
  children 72444 (`candidate/studio_mcp.py`), 72460 (`shuttrr_mcp.py`), 72463 (third child).
- Both windows: identical geometry (86,30, 1180×763). **Name-based targeting is
  unsafe** (`process "AIStudio"` resolves to PID 53468). QA uses
  `first application process whose unix id is 72436` + pixel verification only.
- Studio API: PID 1166 listening on `127.0.0.1:17802` (since Dec 8).
  `GET /` → 200; `GET /api/v1/health` without token → `{"ok":false,"error":"unauthorized"}`
  (auth enforced).
- **LM Studio: NOT running** (no PID 4131, no `:1234` listener, curl empty).
  Model/inference live tests will be BLOCKED unless the candidate or another
  provider supplies a model. Bundles present (9 `.app` dirs incl. phaseE/phaseF2).

## Phase G.1 evidence reviewed

`reports/phase_g1_mcp_gateway_remediation/`: 17 markdown files + CSV + SHA256SUMS
(18 entries). Claims: 406/406 across 16 suites, `DB_PRESERVED: True`, perf table
(discovery p95 0.879 ms, permission p95 1.546 ms, native exec+audit p95 6.287 ms,
one-shot stdio p95 29.987 ms, warm persistent p95 0.071 ms). Sandbox constraints
disclosed by engineering (no GUI, no loopback, no node in sandbox) — this audit
exists to close exactly those gaps on the live host.

## Privacy handling

A full-desktop capture was taken once for window identification; it contained
the owner's personal browser content and was **deleted unpublished**. All filed
evidence will be candidate-window-region captures only.
