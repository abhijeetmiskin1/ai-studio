# AI Studio 1.5.35 — Complete Post-QA Engineering Remediation & Acceptance Report

## A. Baseline & Build Identity
- **Project Scope:** AI Studio native macOS application (`com.abhijeet.aistudio.native`, v1.5.35 build 1) — strictly AI Studio only.
- **Repository:** `/Users/abhijeetmiskin/AppData/Ai studio` (branch `main`).
- **Original Baseline Commit:** `738b4c2022148ca92fd1e40c22c08185bf328cf9`
- **Remediation Commits on `main`:**
  - `d4eb343` — Post-QA defect fixes (`BUG-0001`..`BUG-0018`), native Swift unit tests, and isolated regression suite (`24 files changed, +1550 / -112`).
  - `351f236` — Phase 11 remediation evidence logs and Phase 12 independent code review (`6 files changed, +140 / -3`).
  - `3afc817` — `MCPRegistry.setApproved` rollback fix + `SWIFT-1e` unit test (`6 files changed, +31 / -10`).
  - `df11261` — 3 UI defects caught in full QA screenshot audit (`TabVisuals.swift`, `ContentView.swift`, `ModelLibraryView.swift`).
  - *(Unstaged on working tree by design)* `ManagementViews.swift` — added MCP `Approve`/`Revoke` toggle & status pill on top of owner's pre-existing uncommitted edits.
- **Candidate Build:** `native/AIStudio/build/AI Studio 1.5.35.app` (`Mach-O 64-bit executable arm64`, Swift 6.3.3 release, 0 errors / 0 warnings, `codesign --verify --deep --strict --verbose=2` **PASS**).
- **Candidate Binary SHA-256:** `915d77ef1e4c52a3c8ccd191b18ed4cb082d10076213cdb1a6cfa3fdf9f35950`
- **Installed App (`/Users/abhijeetmiskin/Applications/AI Studio.app`):** Untouched (outside sandboxed Connected Folders; owner install command provided below).
- **Independent QA Reference (Read-Only, Unmodified):** `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/`
- **Remediation Evidence Directory:** `docs/qa/gemini-remediation-evidence/`
- **Pre-Existing Uncommitted Baseline Files Preserved:** `candidate/reports/MODEL_REGISTRY.local.json`, `APIServerView.swift`, `ManagementViews.swift` (owner's prior edits preserved + MCP approval UI added with owner approval), `tests/acceptance_v3.sh`, `tests/acceptance_v4.sh`.
- **Execution Mode Note:** Executed via controlled single-integrator workflow (no fabricated subagent IDs or simulated parallelism).

---

## B. Defect Remediation Matrix

### B1. All 18 Original QA Findings (`BUG-0001`..`BUG-0018`)

| Bug ID | Severity (QA) | Root Cause (Verified) | Fix Implemented | Regression Test | UI Verified | Final Status |
|---|---|---|---|---|---|---|
| **BUG-0001** | High (Reproduced) | `NextGenLabsViews.swift:22` claimed direct Inspect AI/Promptfoo binding while `runner.py` only detected CLIs via `shutil.which` and ran `studio_native`. | Updated Eval Lab subtitle to state Studio Native benchmarks + optional CLI detection; recorded `execution_engine: "studio_native"` in eval artifacts & DB `config_json`. | `test_qa_remediation.py`, `test_nextgen_integrations.py` (PASS) | Compiled; desktop spot-check pending | **Fixed** |
| **BUG-0002** | High (Reproduced) | `EvalRunner.__init__` hardcoded `EVAL_ARTIFACTS_DIR = STUDIO_ROOT / "reports" / "evals"`, causing `test_nextgen_integrations.py` to write 4 mock JSONs into canonical `reports/evals/` (8→12), and omitted timestamps & `is_mock`. | Added injectable `artifacts_dir`, recorded `started_at`, `completed_at`, `is_mock`; isolated `test_nextgen_integrations.py`; preserved all 12 existing files. See `GEMINI_QA_ARTIFACT_SIDE_EFFECT_INVESTIGATION.md`. | `test_qa_remediation.py` (0 new files in `reports/evals/`, PASS) | N/A (backend) | **Fixed** |
| **BUG-0003** | High (Static) | `MCPRegistry.swift` & `MCPToolBridge.swift` accepted arbitrary commands with no approval gate or audit log. | Added `approved: Bool = false`, `setApproved()` (with save-failure rollback), `isSafeCommand()` validation, approval enforcement & secret-redacted `MCPAuditEntry` logging, plus `Approve`/`Revoke` UI in `IntegrationsView`. | `AIStudio --unit-tests` `SWIFT-1a..1e`, `2b` (PASS) | Compiled; desktop spot-check pending | **Fixed** |
| **BUG-0004** | High (Static) | `ChatToolRegistry.select()` advertised `mcp__*` tools, but `validate()` lacked an `mcp__` branch, rejecting every call. | Added `mcp__` validation branch in `ChatToolRegistry.validate()` checking registered/approved specs and required `inputSchema` keys. | `AIStudio --unit-tests` `SWIFT-3a` (PASS) | N/A (core runtime) | **Fixed** |
| **BUG-0005** | Medium (Static) | `MCPRegistry.swift:85-86` set `0o600` on the parent directory (stripping `+x`) and swallowed write errors via `try?`. | Fixed `saveLocked()` to set `0o700` on dir, write atomically, set `0o600` on JSON file, and throw `MCPRegistryError.saveFailed`. | `AIStudio --unit-tests` `SWIFT-1b` (`dir=0o700 file=0o600`, PASS) | N/A (core runtime) | **Fixed** |
| **BUG-0006** | Medium (Static) | `ChatToolRegistry` only checked `..` on paths; `MCPToolBridge` had undrained stderr pipe, SIGTERM-only `stop()`, single-chunk stdout read, and single-`_` split breaking server names containing `_`. | Added `isSafeStudioPath()` blocking absolute escapes/`~`/`\0`; added stderr drain thread, newline-buffered `ingestChunk()`, `SIGTERM`→`SIGKILL` escalation, and `"__"` delimiter parsing. | `AIStudio --unit-tests` `SWIFT-2a`, `3b`, `4` (live chatty/split subprocess, PASS) | N/A (core runtime) | **Fixed** |
| **BUG-0007** | Medium (Reproduced) | Live ports (`17802/17809/17810/17817`) originated in `scripts/ai-studio-candidate`, while Swift hardcoded `17802/17817` with force-unwrapped URLs and no env override support. | Created `StudioPortConfig.swift` as single source of truth matching candidate defaults (`17802/17817/17809/17810/8001`), honoring `AI_STUDIO_*_PORT` overrides, loopback-only, zero force-unwraps; wired into `APIClient` & `ServiceManager`. | `AIStudio --unit-tests` `SWIFT-5`, `test_qa_remediation.py` (PASS) | N/A (config/network) | **Fixed** |
| **BUG-0008** | Medium (Reproduced) | `JobsView.swift` fixed columns consumed ~424pt of 420pt `minWidth`, starving `JOB` to ~20pt and wrapping IDs vertically (`UI-022-jobs-scheduler.png`). | Widened left pane `minWidth` to `520pt`, tightened secondary columns, gave `JOB` `minWidth: 140` + `.lineLimit(1).truncationMode(.middle)`. | Compiled clean (0 warnings) | Sandbox blocks GUI capture; desktop spot-check pending | **Fixed (Pending Live Visual Recapture)** |
| **BUG-0009** | High (Reproduced) | `UsageView.swift` `eventsCard` rendered up to 500 rows eagerly in `VStack` (~4,500+ AX elements), hanging AX `entire contents`. | Replaced `VStack` with `LazyVStack`, capped default visible rows to 50 (+ `Show 50 more`; full export preserved), hid header from AX, added `.accessibilityElement(children: .combine)` per row. | Compiled clean (0 warnings) | Sandbox blocks AX probe (`-10827`); desktop timing pending | **Fixed (Pending Live AX Timing)** |
| **BUG-0010** | Medium (Reproduced) | `candidate/reports/MODEL_REGISTRY.local.json` (8 local models) is an additive overlay on `reports/MODEL_REGISTRY.json` (16 models), but `RegistryStore` appended without collision precedence. | Added `RegistryStore.mergeRegistries(primary:localOverlay:)` enforcing primary-wins precedence on ID collision and tagging overlay entries `local_overlay`. | `AIStudio --unit-tests` `SWIFT-6`, `test_qa_remediation.py` (PASS) | N/A (registry) | **Fixed** |
| **BUG-0011** | Medium (Reproduced) | `ExperimentStore.export_to_mlflow()` wrote fallback bundles to shared `reports/mlflow_bundles/` without prominent fallback marking or test isolation. | Added injectable `bundles_dir`, `*.fallback.mlflow.json` naming, `is_fallback_bundle: True`, `mlflow_sdk_installed: False`, prominent `warning`; isolated test suite. | `test_nextgen_integrations.py`, `test_qa_remediation.py` (PASS) | N/A (backend) | **Fixed** |
| **BUG-0012** | Low (Reproduced) | Committed SQL covered only ~8 legacy tables and `PRAGMA user_version` remained `0`. | Added `SCHEMA_VERSION = 15` / `PRAGMA user_version = 15` in `integrations/core/schema.py` and exported FTS5-shadow-safe canonical DDL (51 objects → 36 tables) to `scripts/studio_schema_canonical.sql`. | `test_qa_remediation.py` (fresh DB: 36 tables, `integrity_check == ok`, `user_version == 15`, PASS) | N/A (database) | **Fixed** |
| **BUG-0013** | Low (Unconfirmed) | Confirmed in `VisualsAndBots.swift:392` & `UI-011-overview.png`: hardcoded `"24 Workspaces"` vs 32 `Workspace` cases. | Replaced with dynamic `"\(Workspace.allCases.count) Workspaces"` (`32 Workspaces`). | `AIStudio --unit-tests` `SWIFT-7`, `test_qa_remediation.py` (PASS) | Compiled; desktop spot-check pending | **Fixed** |
| **BUG-0014** | Low (Reproduced) | `ExperimentStore.ingest_kaggle_telemetry()` called `create_run()` and `finish_run()` milliseconds apart, ignoring manifest timestamps. | Added `started_at`/`ended_at` overrides and parsed manifest/metric timestamps during ingest. | `test_nextgen_integrations.py`, `test_qa_remediation.py` (PASS) | N/A (backend) | **Fixed** |
| **BUG-0015** | Medium (Static) | `tests/acceptance_artifacts.sh` hardcoded `~/AI-Studio` and port `17801`. `tests/acceptance_v4.sh` is a pre-existing uncommitted baseline file. | Fixed `tests/acceptance_artifacts.sh` to resolve `AI_STUDIO_ROOT` dynamically and honor `AI_STUDIO_PORT`. Preserved `acceptance_v4.sh` untouched. | `test_qa_remediation.py` (PASS) | N/A (test harness) | **Fixed** |
| **BUG-0016** | Medium (Reproduced) | `ContentView.swift` sidebar `ScrollView` lacked `ScrollViewReader`, row `.id(workspace)`, auto-scroll, and `.onKeyPress(.upArrow/.downArrow)`. | Wrapped sidebar in `ScrollViewReader`, added `.id(workspace)`, auto-scroll, and `.onKeyPress(.upArrow/.downArrow)` stepping through all 32 destinations including Help. | Compiled clean (0 warnings) | Sandbox blocks GUI capture; desktop spot-check pending | **Fixed (Pending Live Keyboard Check)** |
| **BUG-0017** | Low (Unconfirmed) | Confirmed in `ContentView.swift:283` & `AIStudioApp.swift`: search button only had `.help("...(⌘K)")` with no `.keyboardShortcut("k", modifiers: .command)`. | Added `.keyboardShortcut("k", modifiers: .command)` on Search button + global `CommandMenu("AI Studio")` → `Command Palette (⌘K)`. | Compiled clean (0 warnings) | Sandbox blocks GUI capture; desktop spot-check pending | **Fixed (Pending Live ⌘K Check)** |
| **BUG-0018** | Low (Unconfirmed) | Confirmed QA harness OCR polling loop overhead (~14.1s flat), not an app defect. | No app code change required. Documented frame-counted/in-app timestamp requirement for future latency benchmarks. | N/A | N/A | **Not a Defect (QA Harness Artifact)** |

### B2. 4 Additional UI Defects Caught During Full QA Screenshot Audit
1. **`WorkspaceHeroHeader` 400px Vertical Blowout (`UI-036-model-library.png`, `UI-029-library.png`):** Moved expanding `waveCanvas` from `ZStack` peer into `.background { ... }` on the `HStack` in `TabVisuals.swift` (`df11261`).
2. **Floating Assistant Orb Blocking Chat Send Button (`UI-024-chat.png`):** Hid `FloatingAssistant()` when `state.workspace == .chat` in `ContentView.swift` (`df11261`).
3. **Model Library Mislabeling `mlx-community/*` as `llama.cpp` + Heavy Truncation (`UI-036-model-library.png`):** Fixed `shortRuntime()` to read `registry.runtime` / check `mlx`, widened left list pane to `480pt` (`MODEL` `minWidth: 160` + `.truncationMode(.middle)`), and replaced hardcoded `"fourteen"` with `allModels.count` in `ModelLibraryView.swift` (`df11261`).
4. **Integrations & MCP Missing Approval Control (`UI-039-integrations.png`):** Added `APPROVED`/`UNAPPROVED` `StatusPill`, `Approve`/`Revoke` toggle (with stop-on-revoke), and disabled `Discover` until approved in `ManagementViews.swift`.

---

## C. Database & File Integrity
- **Canonical Database (`registry/studio.db`, read-only URI check):** `PRAGMA integrity_check == ok`, `36` user tables, untouched during all remediation & test runs.
- **Canonical DDL Export (`scripts/studio_schema_canonical.sql`):** 51 DDL objects (FTS5-shadow-safe) reproduce all 36 tables cleanly on a fresh DB with `PRAGMA user_version == 15` and `PRAGMA integrity_check == ok`.
- **Model Registry Precedence:** `reports/MODEL_REGISTRY.json` (16 primary models) wins on ID collision over `candidate/reports/MODEL_REGISTRY.local.json` (8 local overlay models, tagged `local_overlay`, 0 ID overlap).
- **Shared Artifact Preservation:** `reports/evals/` = **12** files (0 added, 0 deleted); `reports/mlflow_bundles/` = **6** files (0 added, 0 deleted).

---

## D. Automated Testing (152 / 152 Checks Passed)
All suites executed serially with zero canonical DB or shared-directory side effects. Full command/timestamp table in `docs/qa/GEMINI_REGRESSION_RESULTS.md`; raw logs in `docs/qa/gemini-remediation-evidence/`.

| Suite | Passed / Total | Failed | Raw Log / Reference |
|---|---|---|---|
| `tests/calc_cases.py` | 41 / 41 | 0 | `GEMINI_REGRESSION_RESULTS.md` |
| `tests/compute_scheduler_test.py` | 31 / 31 | 0 | `GEMINI_REGRESSION_RESULTS.md` |
| `tests/deep_regression_test.py` | 16 / 16 | 0 | `GEMINI_REGRESSION_RESULTS.md` |
| `tests/test_nextgen_integrations.py` (isolated) | 30 / 30 | 0 | `GEMINI_REGRESSION_RESULTS.md` |
| `tests/test_kaggle_gpu_pipeline.py` | 11 / 11 | 0 | `GEMINI_REGRESSION_RESULTS.md` |
| `tests/test_qa_remediation.py` (new) | 10 / 10 | 0 | `gemini-remediation-evidence/python_remediation_tests.log` |
| `AIStudio --unit-tests` (new native Swift suite) | 13 / 13 | 0 | `gemini-remediation-evidence/swift_unit_tests.log` |
| **Total** | **152 / 152** | **0** | **0 side effects** |

---

## E. Integration Availability Matrix (Live Recheck 2026-12-09)

| Integration / Service | Live State | Classification | Notes |
|---|---|---|---|
| **Studio API (`127.0.0.1:17802`)** | UP (PID 1166) | `AVAILABLE_AND_VERIFIED` | Loopback listener active; schema & config verified. |
| **Calculator (`127.0.0.1:17809`)** | UP (PID 1102) | `AVAILABLE_AND_VERIFIED` | 41/41 conformance cases passing. |
| **Compute Fabric (`127.0.0.1:17810`)** | UP (PID 1239) | `AVAILABLE_AND_VERIFIED` | 31/31 scheduler checks passing. |
| **LM Studio (`127.0.0.1:1234`)** | UP (0 loaded) | `CONFIGURED_BUT_OFFLINE` *(for inference)* | Endpoint listening, but 0 models loaded — inference readiness not claimed. |
| **Managed Gateway (`127.0.0.1:17817`)** | DOWN | `CONFIGURED_BUT_OFFLINE` | Opt-in service not started. |
| **ComfyUI (`127.0.0.1:8188`)** | DOWN | `CONFIGURED_BUT_OFFLINE` | Optional visual backend offline; UI honestly reports OFFLINE. |
| **MCP Integration Hub** | Local stdio | `AVAILABLE_AND_VERIFIED` | Approval gate, `0o700`/`0o600` perms, chatty stderr/split-chunk bridge & `mcp__*` validation verified (`SWIFT-1..4`). |
| **Eval Lab (Inspect AI / Promptfoo)** | Studio Native | `OPTIONAL_DEPENDENCY_MISSING` | External CLIs detect-only; UI & artifacts now honestly report `studio_native` + `is_mock`. |
| **Observability (OTel / W3C)** | Local SQLite | `AVAILABLE_AND_VERIFIED` | Zero-egress local-only default verified. |
| **Kaggle / Unsloth** | Auth present | `AVAILABLE_AND_VERIFIED` *(pipeline/guardrails)* | 11/11 pipeline & T4 VRAM guardrail tests pass; no quota-consuming GPU job launched. |
| **MLflow** | SDK absent | `OPTIONAL_DEPENDENCY_MISSING` | Fallback exports clearly marked `*.fallback.mlflow.json` + `is_fallback_bundle: True`. |
| **Dataset Lab** | Local | `AVAILABLE_AND_VERIFIED` | Streaming/checksums/sanitized previews verified in `test_nextgen_integrations.py`. |

---

## F. Real UI Acceptance & Honest Sandbox Boundary
- **Before-Fix Reference:** All 35 filed stills in `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/screenshots/` (visually audited Overview, Usage, Eval Lab, Jobs, Chat, Model Library, Library, Live Models, Downloads, Compute, Training, Experiments, Workflows, Developer, Image Studio, Knowledge, Calculator, API Server, Runtimes, Integrations, Security, Settings, Help).
- **After-Fix Live Capture Limitation:** Inside the macOS agent sandbox, `osascript` / System Events fails with error `-10827` (`kLSNoExecutableErr`) and `/Users/abhijeetmiskin/Applications/AI Studio.app` is outside Connected Folders. Live desktop screenshots, AX `entire contents` latency timing on Usage (`BUG-0009`), and VoiceOver pass are therefore **pending a 60-second owner desktop spot-check** after installing the candidate app (documented in `docs/qa/gemini-remediation-evidence/LIVE_GUI_VERIFICATION_LOG.md`).

---

## G. Security & Privacy (Including `security_audit.py` & `bench_suite.py` Audit)
- **Confirmed Fixes:** MCP approval gate (`BUG-0003`), `mcp__*` schema validation (`BUG-0004`), `0o700`/`0o600` permissions + surfaced errors (`BUG-0005`), studio path confinement + subprocess hardening (`BUG-0006`), loopback-only `StudioPortConfig` (`BUG-0007`), secret-redacted MCP audit entries.
- **`tests/security_audit.py` Code Audit (18 checks):**
  - Checks 1–16 (auth bypass, wrong token, CSRF, Host/Origin, path traversal, symlink `O_NOFOLLOW`, SQLi model ID, oversized body) are **read-only HTTP rejections**.
  - Checks 17–18 (`invalid_parameters`, `concurrent_submissions`) **mutate canonical `registry/studio.db`** by submitting 9 live jobs (`1` invalid image job + `8` `mode_set` jobs) to `127.0.0.1:17802`. Deferred for an explicit owner maintenance window or isolated API instance.
- **`tests/bench_suite.py` Code Audit (18 tasks + latency):**
  - **Zero filesystem/DB mutations** (stdout JSON only), but requires a loaded model on LM Studio `127.0.0.1:1234` (currently 0 loaded) and executes 19 LLM inference calls. Deferred until a model is loaded in an owner benchmark session.
- **Privacy Reminder:** Delete quarantined legacy screenshot `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/screenshots/_invalid_sweep2_quarantine/UI-022-jobs.png` (third-party names from occluding window) and regenerate `SHA256SUMS.txt` before any external distribution.

---

## H. Performance
- **BUG-0009 (Usage AX Hang):** Replaced eager 500-row `VStack` with `LazyVStack` capped at 50 visible rows + `.accessibilityElement(children: .combine)` (reducing eager AX nodes by >90%). Live AX traversal timing pending unlocked desktop session.
- **BUG-0018 (14.1s Navigation):** Confirmed QA harness OCR polling overhead; no app regression. Cold-launch timing remains honestly unmeasured from inside the sandbox.

---

## I. Independent Review
- **Scope:** Full diff review of `d4eb343` (recorded in `docs/qa/gemini-remediation-evidence/INDEPENDENT_CODE_REVIEW_d4eb343.md`) plus follow-up commits `3afc817` and `df11261`.
- **Verdict:** **`SAFE_TO_MERGE_WITH_DOCUMENTED_LIMITATIONS`** (0 blocking issues; the single minor rollback nit in `MCPRegistry.setApproved` was resolved in `3afc817` and verified by `SWIFT-1e`).

---

## J. Final Verdict
**`PASS WITH LIMITATIONS`**

All 18 original QA findings (17 fixed, 1 dispositioned as QA harness artifact) plus 4 additional UI defects caught in the full screenshot audit are resolved, built cleanly into the strictly signed `arm64` candidate app (`SHA-256 915d77ef1e4c52a3c8ccd191b18ed4cb082d10076213cdb1a6cfa3fdf9f35950`), and backed by **152/152** passing automated checks with zero canonical DB or artifact pollution. The remaining documented limitations are strictly environmental/owner-gated: (1) 60-second live desktop visual/AX/VoiceOver spot-check after installing the candidate app, (2) running mutating checks 17–18 of `security_audit.py` and `bench_suite.py` in an owner maintenance window with a loaded LM Studio model, and (3) owner decision on committing the 5 pre-existing uncommitted files (including `ManagementViews.swift`).
