# AI Studio Part 5 — Test & Real-Mac GUI Verification Evidence

**Audit Date:** 2026-12-15  
**Release Candidate:** `native/AIStudio/build/AI Studio 1.7.0-part5-rc.app`  
**Binary SHA-256:** `5f49b17deed040e4bb800467f6a3704a57d94f3512f0070f7bf4bf55f82bb678`

## 1. Automated Test Results (Exact Numerators / Denominators)

| Test Suite | Command Executed | Passed / Total | Notes |
|---|---|---|---|
| **Part 5 Intelligence & Diagnostics** (`tests/test_part5_intelligence.py`) | `python3 -m unittest discover -s tests -p "test_*.py" -v` | **5 / 5** | RAG offline BM25 fallback + WAL, Hybrid RRF `k=60` + `eval` (`Recall@3=1.0`, `MRR=1.0`), Router resident reuse / manual override / headroom downgrade, Diagnostics secret redaction + `0o600` export. |
| **Phase 2 Central Platform** (`tests/test_phase2_platform.py`) | `python3 -m unittest discover -s tests -p "test_*.py" -v` | **11 / 11** | Full platform regression suite (`16/16` combined in `0.783s`). |
| **Part 3 Remediation Suite** (`tests/test_part3_remediations.py`) | `python3 tests/test_part3_remediations.py` | **3 / 3** | `BUG-013` 8-way atomic `job-next --claim` (0 duplicates), SQLite WAL + `synchronous=NORMAL`, `job-worker` syntax & `jq` coalesce. |
| **Deterministic Calculator Suite** (`tests/calc_cases.py`) | `environments/math/bin/python3 tests/calc_cases.py` | **41 / 41** | Exact arithmetic, fractions, units (`pint`), symbolic algebra & matrices (`sympy`). |
| **Native Swift Unit Tests** (`RemediationUnitTests.swift`) | `"build/AI Studio 1.7.0-part5-rc.app/Contents/MacOS/AIStudio" --unit-tests` | **54 / 54** | Includes `SWIFT-20` (`BUG-012` MCP 2026-07-28 `_meta`) and new `SWIFT-21` (Part 5 `DiagnosticsEnvelope` & `RouteDecision` explainability decoding). |
| **Code Signing Verification** | `codesign --verify --deep --strict --verbose=2 "build/AI Studio 1.7.0-part5-rc.app"` | **1 / 1** | `valid on disk`, `satisfies its Designated Requirement`. |

**Total Automated Checks Executed & Passed in Part 5 Verification:** **115 / 115** (0 failed, 0 skipped).

## 2. Live CLI Evidence (Measured on Real Mac)

- **Diagnostics Export (`AI_STUDIO_DB="candidate/registry/studio.db" python3 scripts/studio_diagnostics.py --no-probe --export`):**
  - Returned `schema_version: "1.0"`, `privacy_redacted: true`, `health_status: "healthy"`, `integrity: "ok"`, `journal_mode: "wal"`, `synchronous: 1`, `mcp_servers: 12`, and exported redacted JSON to `reports/diagnostics/diag_20261215_170849Z.json` (`0o600`).
- **Explainable Router (`python3 scripts/router.py`):**
  - `"write a formal proof of convergence"` → selected `qwen3.8-9b-distill` (`fallback: true`, `est_mb: 6981`, `admission_mb: 8478`, `privacy_boundary: "local_only"`) with full `explanation` and `candidates_considered` breakdown explaining why `qwen3.8-27b-mlx` (21500 MB) did not fit.
  - `"summarize my meeting notes"` → selected `qwen3.8-9b-distill` (`context: 8192`, `fallback: false`, `privacy_boundary: "local_only"`).

## 3. Real-Mac GUI Verification

- **Artifact:** `AI_STUDIO_AUDIT/SCREENSHOTS/03_part5_overview_and_processes.png`
- **Verified Live in `AI Studio 1.7.0-part5-rc.app`:**
  - Clean launch after quitting prior instance; `Overview` renders `Engine Online · Loopback Verified`, `MEMORY HEADROOM 80% (Admission 16.2 GB)`, `DISK FREE 1380.5 GB of 1995 GB total`, `Native SwiftUI · 33 Workspaces`, `Model Optimization` directly below `Live Models`, and `Help` + `Processes` footer controls.
  - Clicking the toolbar `Processes` button opens `Processes & services` popover showing live status for `Studio API (127.0.0.1:17802 Running)`, `Managed gateway (127.0.0.1:17817 Running)`, `Calculator (127.0.0.1:17809 Running)`, `Compute fabric (127.0.0.1:17810 Running)`, `ACE-Step music (127.0.0.1:8001 Stopped)`, `Model Optimization (127.0.0.1:10100 Stopped)`, `LM Studio (127.0.0.1:1234 Not verified)`, and Memory metrics.
- **Observed GUI Limitation (Honest Disclosure):**
  - Inside the SkyLight virtual display, wheel/drag scroll events did not scroll the child `NSPopover` `ScrollView` down to the bottom `Self-Diagnostics (Privacy-Redacted)` section, so clicking **Run Check** / **Export JSON** visually inside the popover was not exercised via mouse automation (the underlying `studio_diagnostics.py`, `/api/diagnostics`, and Swift `DiagnosticsEnvelope` decoding `SWIFT-21` are all verified). Moving the Self-Diagnostics section above the fold in `ProcessesPopover` is logged as P1 polish.
