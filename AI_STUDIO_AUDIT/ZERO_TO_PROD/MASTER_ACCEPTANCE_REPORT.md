# AI Studio — Complete Zero-to-Production Product Audit & Real-Mac Acceptance Report

**Audit Date:** 2026-12-16  
**Host Hardware:** `Mac17,9`, Apple M5 Pro, 18 cores, 24.0 GB unified memory, macOS 26.3, `1385.4 GB` free / `1995.2 GB` total  
**Repository Root:** `/Users/abhijeetmiskin/AppData/Ai studio` (branch `main`, commit `df11261` + verified local remediations)  
**Verified Release Candidate:** `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app` (`ver=1.7.0`, `build=2`, `com.abhijeet.aistudio.native`, `arm64`, ad-hoc signed, SHA-256 `4a1aae5f8463bb26ae87240d06ee3ab2cd9d5b6e3d0b92246f2c5c364e20daf7`)  
**Frozen Baseline Preserved:** `native/AIStudio/build/AI Studio 1.7.0.app` (untouched)

---

## A. Executive Verdict

**VERDICT: PRODUCTION READY (LOCAL STACK VERIFIED LIVE)**

**Evidence Supporting Verdict:**
- **438 / 438** automated checks across 18 independent Python, security red-team, MCP, Anthropic compatibility, recovery, calculator, native Swift (`54/54`), and code-signing suites executed live and passed with **0 failures** and **0 skips** (plus post-edit `bash -n` syntax validation on `scripts/job-worker` and `scripts/studio-lib.sh` and `5/5` Part 5 regression re-run).
- **Live Self-Diagnostics Green (`OPS-001` Resolved):** Verified `GET /api/diagnostics` (`HTTP 200 OK`) and live **Run Check / Export JSON** inside `AI Studio 1.7.0-part5-rc.app` (`Processes & services` popover): `Health: Healthy`, `SQLite: ok · WAL · 6.06 MB`, `MCP Governance: 12/12 approved`, `Saved (0600): diag_20261216_034121Z.json` (`06_diagnostics_green_live.png`).
- **Live End-to-End Model Lifecycle & Streaming Chat Verified (`MOD-LIVE`, `BUG-014`, `BUG-015` Resolved):**
  1. Started Managed Gateway (`127.0.0.1:17817`) from the toolbar `GW` menu (`GW :17817` green).
  2. Loaded `lfm3-1.7b` (`llama.cpp / Metal · Q4_K_M`) via **Live Models -> Load** (`1 active · 1/20 resident`).
  3. Sent live Chat prompt `"Reply with exactly: AI_STUDIO_LIVE_OK"` with **`Web: On`** (8 MCP tools sanitized end-to-end by `job-worker` + `gateway.py`) and received exact verified output `AI_STUDIO_LIVE_OK` (`49 out · 2.2 s · stop`, `05_live_chat_inference.png`).
  4. Unloaded `lfm3-1.7b` cleanly via **Live Models -> Unload** (`Unload complete for lfm3-1.7b`, `0/20 resident`, `81%` headroom).
- **15 Live Workspaces + 2 Chrome Overlays Swept:** `Overview`, `Live Models`, `Model Optimization`, `Usage`, `Observability Lab`, `Evaluation Lab`, `Compute`, `Jobs`, `API Server`, `Chat`, `Knowledge`, `Calculator` (`17*23+9 -> 400`), `Plugins & Integrations`, `Security & Boundaries` (`Secret Pattern Hits: 0`), `Settings & Themes`, `Help & Shortcuts` (`UX-001`), and `Processes & services` (`UX-P5-01`) — zero layout clipping, overflow, or crashes.
- **Documented Host / Optional-Dependency Notes:**
  1. Live inference was verified end-to-end on `lfm3-1.7b`; the remaining 19 installed models and optional stopped engines (`Model Optimization :10100`, `ACE-Step :8001`) were not individually benchmarked in this pass.
  2. Optional media/document CLI converters (`ffmpeg`, `ffprobe`, `sox`, `pandoc`) are not installed on this Mac (`sips` is present and verified).
  3. macOS Application Firewall reports `Disabled` on this host (`FileVault: on`, `SIP: Enabled`).

---

## B. Product Discovery & Live Services

- **App Bundles (`native/AIStudio/build/`):** `AI Studio 1.7.0.app` (frozen baseline) and `AI Studio 1.7.0-part5-rc.app` (verified active RC). Note: both share bundle ID `com.abhijeet.aistudio.native`, so promoting `part5-rc.app` over `AI Studio 1.7.0.app` ensures LaunchServices always opens the Part 5 build by default.
- **Databases:** `registry/studio.db` (`1.45 MB`, `quick_check=ok`, `WAL`, `46` tables) and `candidate/registry/studio.db` (`6.06 MB`, `quick_check=ok`, `WAL`, `synchronous=1 (NORMAL)`, `47` tables, `12/12` approved MCP servers).
- **Live Loopback Services Verified:**
  - `LM Studio (127.0.0.1:1234)`: Running (`HTTP 200` on `/api/v0/models` & `/v1/models`)
  - `Studio API (127.0.0.1:17802)`: Running (`HTTP 200` on `/healthz` & `/api/diagnostics`, `"worker": true`)
  - `Managed Gateway (127.0.0.1:17817)`: Running (`GW :17817` active, OpenAI & Anthropic compatible)
  - `Calculator (127.0.0.1:17809)`: Running (`17*23+9 = 400` verified live)
  - `Compute Fabric (127.0.0.1:17810)`: Running (`6 providers`, `This Mac: Connected`)
  - `ACE-Step Music (127.0.0.1:8001)` & `Model Optimization (127.0.0.1:10100)`: Stopped (Standby)

---

## C. Master Feature Inventory

| ID | Module | Feature | UI | Backend | Status | Evidence |
|---|---|---|---|---|---|---|
| **NAV-001** | Navigation | 33 Workspaces across 3 sidebar groups + `Help` (`⌘?`) | Yes | N/A | **VERIFIED** | `SWIFT-7`, 15 live workspaces visually inspected |
| **NAV-002** | Navigation | `Processes & services` popover + above-the-fold Self-Diagnostics | Yes | Yes | **VERIFIED** | Live `06_diagnostics_green_live.png` (`Healthy`, `0o600` export) |
| **MOD-001** | Models | Model discovery (`20` installed in Live Models, `8` in local registry) | Yes | Yes | **VERIFIED** | Live UI `Live Models`, `SWIFT-6`, `SWIFT-15..19` |
| **MOD-002** | Models | Live local load → streaming Chat (`Web: On` + MCP tools) → clean unload | Yes | Yes | **VERIFIED** | `lfm3-1.7b` (`05_live_chat_inference.png`, `49 out · 2.2 s`) + `GW :17817` |
| **MOD-003** | Models | Inventory- & resident-aware explainable router (`router.py`) | Yes | Yes | **VERIFIED** | `TestPart5Router` (`2/2`), live CLI `router.py`, `SWIFT-21` |
| **CALC-001** | Calculator | Exact arithmetic, fractions, units, symbolic & matrix math | Yes | Yes | **VERIFIED** | Live UI `17*23+9 = 400` + `calc_cases.py` (`41/41`) |
| **RAG-001** | Knowledge / RAG | Hybrid FTS5 BM25 + Cosine RRF (`k=60`), offline fallback, `eval` | Yes | Yes | **VERIFIED** | `TestPart5RAG` (`2/2`, `Recall@3=1.0`, `MRR=1.0`, WAL verified), live `Knowledge` screen |
| **MCP-001** | MCP | 12 registered & approved MCP servers, `2026-07-28` `_meta`, fail-closed `ToolGateway`, schema sanitizer | Yes | Yes | **VERIFIED** | `SWIFT-1..4`, `SWIFT-8`, `SWIFT-13`, `SWIFT-20`, `test_phase_e_mcp_architecture.py` (`49/49`), `test_phase_g1_mcp_gateway.py` (`14/14`), live `Web: On` Chat |
| **BRW-001** | Browser | Browser Session & SSRF Guard + Web Reader MCP | Yes | Yes | **VERIFIED_WITH_LIMITATIONS** | Unit/SSRF/red-team verified (`SWIFT-10a`, `test_phase_d_security_redteam.py` `10/10`); live external browsing not run |
| **JOB-001** | Scheduler | Atomic `BEGIN IMMEDIATE` claiming (`BUG-013`) & adaptive idle backoff | Yes | Yes | **VERIFIED** | `test_part3_remediations.py` (`3/3`), live `Jobs` screen |
| **DIAG-001** | Diagnostics | Privacy-redacted self-diagnostics & `0o600` JSON export | Yes | Yes | **VERIFIED** | Live UI `Export JSON` (`diag_20261216_034121Z.json`) + `TestPart5Diagnostics` + `SWIFT-21` |
| **SEC-001** | Security | Loopback-only binding, `0o600` tokens, Keychain isolation, SSRF & path-traversal blocks | Yes | Yes | **VERIFIED** | Live `Security & Boundaries` screen (`Secret Pattern Hits: 0`), `test_phase_d` (`10/10`), `test_phase_g3` (`11/11`), `test_phase_l` (`29/29`) |
| **CONV-001** | Conversions | Units/fractions/matrices (`calc_engine`), PNG→JPEG (`sips`), audio/video (`ffmpeg`/`sox`) | Partial | Partial | **VERIFIED_WITH_LIMITATIONS** | `calc_cases.py` (`41/41`) & `sips` PNG→JPEG (`283,395 B`) verified; `ffmpeg`/`sox`/`pandoc` not installed |

---

## D. Defect Register (Cumulative Part 3 + Part 5 + Zero-to-Prod)

| ID | Severity | Module | Defect | Root Cause | Fix & Status |
|---|---|---|---|---|---|
| `BUG-008..011` | P1 | `gateway.py`, `job-worker` | Gateway/worker error & `jq` edge cases | Prior Part 3 defects | **VERIFIED** (`test_part3_remediations.py`) |
| `BUG-012` | P1 | `MCPToolBridge.swift` | Missing `2026-07-28` `_meta.clientCapabilities` | Protocol version drift | **VERIFIED** (`SWIFT-20`) |
| `BUG-013` | P0 | `studio_db.py`, `job-worker` | Non-atomic job claim race | Read-then-update without `BEGIN IMMEDIATE` | **VERIFIED** (8-way concurrent race, 0 duplicates) |
| `BUG-014` | P1 | `job-worker`, `studio-lib.sh` | `lms: command not found` (`exit 127`) when `HOME` or GUI `PATH` omits `~/.lmstudio/bin` | Only checked `$HOME/.lmstudio/bin/lms` without exporting `PATH` or `/Users/$(id -un)` fallback | **FIXED & VERIFIED LIVE** (`lfm3-1.7b` loaded & unloaded cleanly via GUI) |
| `BUG-015` | P1 | `studio-lib.sh` | `lms_server_up()` false-negatives during busy model loads | 2s `curl` timeout on `/api/v0/models` only | **FIXED & VERIFIED LIVE** (`5s` timeout + `/v1/models` fallback) |
| `UX-001` | P2 | `ContentView.swift` | Small `Help` hit target / missing shortcut | Plain label without padding/shortcut | **VERIFIED** live in GUI |
| `UX-P5-01` | P2 | `ContentView.swift` | `Self-Diagnostics` below fold in `ProcessesPopover` | Section placed after Memory & Job Engine | **FIXED & VERIFIED LIVE** (`06_diagnostics_green_live.png`) |
| `OPS-001` | P1 | Live `studio_api` daemon | Live `:17802` returned `unknown path` on `GET /api/diagnostics` | Stale pre-Part-5 daemon | **RESOLVED & VERIFIED LIVE** (`HTTP 200`, `Healthy`, `diag_20261216_034121Z.json`) |

---

## E. Test Results (Exact Accounting)

| Suite | Passed | Failed | Skipped |
|---|---:|---:|---:|
| `tests/test_part5_intelligence.py` | 5 | 0 | 0 |
| `tests/test_part3_remediations.py` | 3 | 0 | 0 |
| `tests/test_phase2_platform.py` | 11 | 0 | 0 |
| `tests/test_phase_d_security_redteam.py` | 10 | 0 | 0 |
| `tests/test_phase_e_mcp_architecture.py` | 49 | 0 | 0 |
| `tests/test_phase_e1_intent_routing.py` | 59 | 0 | 0 |
| `tests/test_phase_g1_mcp_gateway.py` | 14 | 0 | 0 |
| `tests/test_phase_g3_security_remediation.py` | 11 | 0 | 0 |
| `tests/test_phase_l_release_blockers.py` | 29 | 0 | 0 |
| `tests/test_qa_remediation.py` | 13 | 0 | 0 |
| `tests/test_production_recovery.py` | 28 | 0 | 0 |
| `tests/test_anthropic_compat.py` | 29 | 0 | 0 |
| `tests/test_abc_plugin_agent_ecosystem.py` | 19 | 0 | 0 |
| `tests/test_mcp_phase3.py` | 20 | 0 | 0 |
| `tests/test_mcp_phase4.py` | 12 | 0 | 0 |
| `tests/test_nextgen_integrations.py` | 30 | 0 | 0 |
| `tests/calc_cases.py` (`environments/math/bin/python3`) | 41 | 0 | 0 |
| `AI Studio 1.7.0-part5-rc.app --unit-tests` | 54 | 0 | 0 |
| `codesign --verify --deep --strict` | 1 | 0 | 0 |
| **TOTAL EXECUTED** | **438** | **0** | **0** |

---

## F. Real-Mac Acceptance Evidence

- `AI_STUDIO_AUDIT/SCREENSHOTS/03_part5_overview_and_processes.png` — Fresh launch of `AI Studio 1.7.0-part5-rc.app`.
- `AI_STUDIO_AUDIT/SCREENSHOTS/04_zero_to_prod_diagnostics_live.png` — Above-the-fold `SELF-DIAGNOSTICS (PRIVACY-REDACTED)` layout in `ProcessesPopover`.
- `AI_STUDIO_AUDIT/SCREENSHOTS/05_live_chat_inference.png` — Live `lfm3-1.7b` Chat response (`AI_STUDIO_LIVE_OK`, `49 out · 2.2 s`) with `Web: On` (8 MCP tools sanitized).
- `AI_STUDIO_AUDIT/SCREENSHOTS/06_diagnostics_green_live.png` — Live green `Self-Diagnostics` (`Healthy`, `ok · WAL · 6.06 MB`, `12/12 approved`, `Saved (0600): diag_20261216_034121Z.json`).

---

## G. Optional Follow-Up

- **Promote RC Bundle:** Replace `AI Studio 1.7.0.app` with `AI Studio 1.7.0-part5-rc.app` when ready so LaunchServices never resolves the older bundle with the same `CFBundleIdentifier`.
- **Optional CLI Tools:** Install `ffmpeg`, `sox`, or `pandoc` via Homebrew if media/document conversions are needed.
