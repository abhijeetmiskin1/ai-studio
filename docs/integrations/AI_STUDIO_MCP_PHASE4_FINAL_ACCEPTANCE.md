# AI Studio 1.5.35 — MCP Phase 4 Final Acceptance Report

**Date:** 2026-12-10  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch / Base Commit:** `main` @ `df11261` (uncommitted working tree; no commit, push, reset, clean, or install performed)  
**Final Repackaged Candidate:** `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app`  
- Binary SHA-256: `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4`  
- Architecture / Version / Signature: `arm64` · `1.5.35` · Ad-hoc signed (`codesign --verify --deep --strict` passed)  
**Evidence Package:** `reports/mcp_phase4_final_acceptance/` (`SHA256SUMS.txt` verified 6/6 **OK** from repo root)

---

## 1. Final Verdict & Component Classifications

**Overall Phase 4 Engineering Verdict:** **PARTIAL (Engineering & Automated Closure VERIFIED; Live Desktop GUI, Live Colab Browser Pairing & Live Shuttrr `:8484` Daemon Remain Owner/Interactive Desktop Gates)**

| Component | Classification | Grounded Evidence |
|---|---|---|
| Baseline & Prior Bundle Preservation | **VERIFIED** | `AI Studio 1.5.35.app` (`ae9511c4...`), `phase3` (`ed42a67f...`), and `phase3qa` (`5841c785...`) preserved untouched; `candidate/config/mcp_servers.json` mode `0600`. |
| `MCPRegistry` Persistence Error Handling | **VERIFIED** | `remove()`, `setEnabled()`, `setApproved()`, `add()`, `update()`, `reload()` throw on persistence/parse errors, roll back in-memory `servers`/`specs`, preserve original file via atomic write + `0o700`/`0o600` perms, sanitize credentials in error text (`SWIFT-8a..8e` PASS). |
| Colab Connection-State Semantics (Code & UI) | **VERIFIED (Code)** / **BLOCKED (Live Browser Pairing)** | Explicit 7-state `ColabConnectionState` distinguishes `disconnected`, `processStarted`, `protocolInitialized`, `websocketListenerAvailable`, `browserPaired`, `notebookSessionAvailable`, `error` (`SWIFT-9` PASS). `IntegrationsView` shows amber `PROTOCOL ONLY (UNPAIRED)` for `colab-mcp`. Live browser pairing & `ws://localhost:0` bind remain **BLOCKED** in sandbox. |
| Shuttrr MCP Bridge & Live Daemon | **VERIFIED (Stdio)** / **BLOCKED (Live `:8484` Daemon)** | Stdio init, 20-tool discovery, `download_model(confirm=false)`, missing-arg/invalid-action/offline `:8484` error propagation, and 3x reconnect/resync (`413.3 ms`) verified (`P4-5..P4-9`). Live `:8484` daemon is **BLOCKED**: `candidate/environments/shuttrr/daemon` has no compiled binary (`target/` absent) and sandbox restricts loopback socket binding. |
| Calculator Regression Discrepancy (`41/41` vs `32/41`) | **VERIFIED** | Purely environmental interpreter mismatch — zero code regression. Project math venv `environments/math/bin/python` (Python `3.15.2`, `pint 0.26.2`, `sympy 1.14.0`) passes **41/41** (`P4-12`). |
| MCP Database Isolation | **VERIFIED** | `nextgen_cli.py --db <tmp>`, `AI_STUDIO_DB=<tmp>`, `STUDIO_REGISTRY_DB=<tmp>`, and `MCPHub(db_path=<tmp>)` all isolate cleanly (`P4-1..P4-4`, `P4-11`, `P3-18`). Canonical `registry/studio.db` (`6840660596cbdee385bf8396a1c82f54f44492d7dc58415457b0eb17fc24fe50`) and `candidate/registry/studio.db` (`f90bce6d294053cbc7c5454f6b7b3af712ab4fe7cf3015551095799ab29fd701`) verified byte-for-byte unchanged across all 12 suites. |
| Full Automated Regression (12 Suites) | **VERIFIED** | **251/251 checks passed** across all 11 Python suites + 19/19 Swift native unit tests (`full_regression_output.txt`). |
| Final Candidate Repackaging (`AI Studio 1.5.35-mcp-final.app`) | **VERIFIED** | Separate `arm64` release bundle built cleanly (42.73s), ad-hoc signed, verified `--deep --strict`, 19/19 Swift unit tests passing. |
| Final Candidate Live macOS GUI Acceptance & Screenshots | **BLOCKED** | Headless sandbox has no WindowServer/Screen Recording session; owner/Claude must launch `AI Studio 1.5.35-mcp-final.app` on the live desktop per `AI_STUDIO_MCP_FINAL_OWNER_GUIDE.md`. |
| Independent Claude Code Desktop QA on Final Candidate | **NOT EXECUTED (Pending Handoff)** | Frozen final candidate + `AI_STUDIO_MCP_FINAL_CLAUDE_HANDOFF.md` ready for read-only Claude QA. |

---

## 2. Preserved & Final Candidate Binary Checksums

| Bundle | Binary SHA-256 | Status |
|---|---|---|
| `native/AIStudio/build/AI Studio 1.5.35.app` | `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-phase3.app` | `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-phase3qa.app` | `5841c785336057fb8e9a6c747677b48b6a14f102879bb270ec5dcd99b3d151e9` | Preserved untouched |
| `native/AIStudio/build/AI Studio 1.5.35-mcp-final.app` | `93e88a5158235543ea738075de74b935a3b39eedd1e3c758fd989676a10c47b4` | **New Phase 4 Final Candidate** |

---

## 3. Code Changes Implemented in Phase 4

1. **`native/AIStudio/Sources/AIStudio/Core/MCPRegistry.swift`**:
   - Removed all `try?` error swallowing in `remove(id:)` and `setEnabled(_:_:)`; all mutating operations (`add`, `update`, `setApproved`, `setEnabled`, `remove`) now `throws` and atomically roll back in-memory `servers` and `specs` if disk persistence fails.
   - Added throwing `reload()` with `lastLoadError` tracking for invalid/corrupted JSON.
   - Added `sanitizeError(_:)` to redact Bearer tokens, `token=`, `api_key=`, `secret=`, `password=`, and `sk-` patterns before surfacing errors.
   - Preserved `.atomic` writes with `0o700` directory and `0o600` file permissions.
2. **`native/AIStudio/Sources/AIStudio/Core/ColabMCPClient.swift` & `ColabComputeView.swift`**:
   - Added 7-state `ColabConnectionState` (`disconnected`, `processStarted`, `protocolInitialized`, `websocketListenerAvailable(port:)`, `browserPaired`, `notebookSessionAvailable`, `error(String)`).
   - `isNotebookVerified` returns `true` only for `.notebookSessionAvailable`; `Run CPU Check` requires `isBrowserPairedOrReady`.
   - Hardened `ColabMCPClient.isRunning()` to verify `running && (process?.isRunning ?? false)`.
3. **`native/AIStudio/Sources/AIStudio/Features/ManagementViews.swift`**:
   - Updated `IntegrationsView` (`mcpServerRow`) to catch and display `MCPRegistry` persistence errors for `Toggle`, `Approve/Revoke`, and `Remove`, persisting removal before stopping the client so a failed write never looks successful.
   - Updated `colab-mcp` row to display amber `PROTOCOL ONLY (UNPAIRED)` instead of green `CONNECTED` when only the local stdio process is initialized.
4. **`integrations/nextgen_cli.py`**:
   - Added `--db` / `--db-path` CLI flag support and explicit `db_path` propagation to `ensure_schema()` and `MCPHub()`.
5. **`native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift`**:
   - Added 6 new Phase 4 unit tests (`SWIFT-8a..8e`, `SWIFT-9`) bringing native Swift tests to **19/19 PASS**.
6. **`tests/test_mcp_phase3.py` & `tests/test_mcp_phase4.py`**:
   - Fixed WAL-safe read-only URI opening (`mode=ro&immutable=1`) in `test_mcp_phase3.py` and added 12-check `tests/test_mcp_phase4.py` evidence generator.
