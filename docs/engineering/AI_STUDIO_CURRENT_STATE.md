# AI Studio — Verified Current State

**Captured:** 2026-12-09 (PST)  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Application Identity:** `AI Studio` v1.5.35 (Build `1`, Bundle ID `com.abhijeet.aistudio.native`, `arm64`)  
**QA Baseline Commit:** `738b4c2022148ca92fd1e40c22c08185bf328cf9` (branch `main`)  
**Current Branch HEAD:** `df11261` (4 commits ahead of QA baseline; additional final remediation & polish changes staged/unstaged in working tree awaiting owner commit approval)

---

## 1. Candidate Build & Code Signature

| Artifact | Value |
|---|---|
| Candidate App Bundle | `/Users/abhijeetmiskin/AppData/Ai studio/native/AIStudio/build/AI Studio 1.5.35.app` |
| Candidate Binary | `native/AIStudio/build/AI Studio 1.5.35.app/Contents/MacOS/AIStudio` |
| Binary SHA-256 | `06db22c420252eb0aa06fcaf1c170e6a862d8d1def8502ab53a4bf2cf92bbc3f` |
| Code Signature | Ad-hoc signed (`codesign --force --deep --sign -`), verified `--verify --deep --strict --verbose=2` (`valid on disk`, `satisfies its Designated Requirement`) |
| Installed `/Users/abhijeetmiskin/Applications/AI Studio.app` | **Not modified** (outside Connected Folders sandbox & requires explicit owner install approval) |

---

## 2. Git Commit Lineage (Since QA Baseline)

1. `738b4c2` — Original independent Claude QA baseline (`PASS WITH LIMITATIONS`, 18 bugs filed).
2. `d4eb343` — Complete root-cause remediation for `BUG-0001`..`BUG-0018`, `StudioPortConfig.swift`, `RemediationUnitTests.swift`, `scripts/studio_schema_canonical.sql`, `tests/test_qa_remediation.py`.
3. `351f236` — Phase 11 remediation evidence logs (`docs/qa/gemini-remediation-evidence/`) and Phase 12 independent code review.
4. `3afc817` — `MCPRegistry.setApproved` in-memory rollback on save failure + `SWIFT-1e` unit test.
5. `df11261` — Screenshot-audit UI fixes (`TabVisuals.swift` hero header height fix, `ContentView.swift` floating assistant orb clearance, `ModelLibraryView.swift` MLX runtime attribution & column widths).
6. **Working tree (awaiting owner approval to commit):**
   - `ManagementViews.swift`: User-approved MCP `Approve`/`Revoke` toggle & `APPROVED`/`UNAPPROVED` badge in `IntegrationsView` (preserving pre-existing user edits).
   - `VoiceAndAudioViews.swift`: Widened Voice (`110 -> 135`) & Transcription (`130 -> 165`) Language pickers to prevent `"en"`/`"English"` clipping.
   - `NextGenLabsViews.swift`: Aligned Observability Lab `OTel Spans` KPI card to 1 line so all 4 KPI cards match height.
   - `integrations/mcp/hub.py`, `integrations/core/schema.py`, `scripts/studio_schema_canonical.sql`: Added `prompts/list` discovery (`kind='prompt'`, `prompts_count`) to `MCPHub.sync_server()`.
   - `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift`: Added `resolveExecutablePath()` for legacy bare MCP command names (e.g. `"python3"`) against `["/usr/bin", "/bin", "/opt/homebrew/bin"]`.
   - `tests/test_qa_remediation.py`: Expanded from 10 to 13 checks covering MCP `prompts/list`, tracer zero-egress default, and executable resolution.

---

## 3. Live Local Services & Runtime Environment (2026-12-09)

| Service | Endpoint | Observed Live Status |
|---|---|---|
| Studio API | `127.0.0.1:17802` | **UP** (Python PID 1166) |
| Calculator Engine | `127.0.0.1:17809` | **UP** (Python PID 1102) |
| Compute Scheduler | `127.0.0.1:17810` | **UP** (Python PID 1239) |
| LM Studio | `127.0.0.1:1234` | **UP** (0 loaded models) |
| Managed Gateway | `127.0.0.1:17817` | **DOWN** (not started) |
| ComfyUI | `127.0.0.1:8188` | **DOWN** (optional, not running) |

**Optional Python/CLI dependencies in default PATH:** `mlflow`, `inspect_ai`, `datasets`, `pyarrow`, `opentelemetry`, `langfuse`, `unsloth`, `inspect`, `promptfoo`, `npx`, `kaggle`, `ffmpeg`, `ollama` are not installed in the sandbox default Python/PATH (Math venv `./environments/math/bin/python3` has `sympy` and `pint`).

---

## 4. Canonical Data & Integrity Verification

- `registry/studio.db`: **Untouched**, `PRAGMA integrity_check == ok`, 36 tables (`PRAGMA user_version == 0` in untouched live DB; `ensure_schema()` & `scripts/studio_schema_canonical.sql` migrate cleanly to `user_version == 15`).
- `reports/evals/`: **12** files (unchanged; zero test pollution).
- `reports/mlflow_bundles/`: **6** files (unchanged; zero test pollution).
- `docs/qa/AI_STUDIO_QA_EVIDENCE_20261208_225356/`: **Read-only, untouched**.
