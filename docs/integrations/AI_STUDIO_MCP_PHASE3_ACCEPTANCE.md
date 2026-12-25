# AI Studio 1.5.35 — MCP Ecosystem Phase 3 Engineering Acceptance Report

**Date:** 2026-12-09  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio` (Native app: `native/AIStudio/`)  
**Git Branch / HEAD:** `main` @ `df11261` (uncommitted working tree; no commit/push/reset performed)  
**Baseline Candidate (Preserved):** `native/AIStudio/build/AI Studio 1.5.35.app`  
- Binary SHA-256: `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc` (unchanged)  
**Phase 3 Candidate (Separate Build):** `native/AIStudio/build/AI Studio 1.5.35-phase3.app`  
- Binary SHA-256: `ed42a67f90eaefb97d8b17205814929179fa8679fcf5883359c78db73e8d1ca5`  
- Code signature: Ad-hoc signed (`codesign --verify --deep --strict` passed)  
**Evidence Directory:** `reports/mcp_phase3_acceptance/` (manifest: `SHA256SUMS.txt`)  
**Tool Matrix:** `docs/integrations/AI_STUDIO_MCP_PHASE3_TOOL_MATRIX.csv`

---

## 1. Executive Classification Summary

Every Phase 3 requirement is classified strictly using observed execution evidence:

| Area | Classification | Grounded Summary |
|---|---|---|
| Baseline Preservation & Non-Destructive Build | **VERIFIED** | Baseline `AI Studio 1.5.35.app` SHA-256 unchanged; Phase 3 packaged separately as `AI Studio 1.5.35-phase3.app`; `reports/evals/` (12) and `reports/mlflow_bundles/` (6) intact. |
| Canonical DB Schema-Version Investigation | **VERIFIED** | Root cause of `user_version=0` vs v16 established (see Section 2). |
| `local-ai-studio` (`mcp-local-studio`) Discovery & Local Capabilities | **VERIFIED** | `2026-07-28` handshake; 36 tools full catalog / 17 scoped when `:17802` live (QA3-002 correction), 4 resources, 3 prompts; `resources/read(studio://openapi)` and all 3 `prompts/get` verified live over stdio. |
| `local-ai-studio` Backend-Dependent Tools (`studio_api :17802`) | **PARTIAL** | Stdio registration, schema validation, unknown-tool error handling, and offline error propagation verified; live HTTP execution against `:17802` requires running `studio_api` outside sandbox. |
| `shuttrr` (`mcp-shuttrr`) Discovery & Safe/Error Tool Calls | **VERIFIED** | `2025-06-18` handshake; 20 tools; `download_model(confirm=false)` returns safe `structuredContent`; missing-arg, invalid-action, and offline engine (`:8484`) errors propagate cleanly. |
| `shuttrr` Live Image/Video Engine Calls (`:8484`) | **PARTIAL** | Requires live Shuttrr daemon on `:8484` outside sandbox. |
| `ai-studio` Root CLI (`integrations/mcp/studio_mcp.py`) | **VERIFIED** | `2026-07-28` handshake; 31 tools full catalog / 12 scoped when `:17802` live (QA3-002 correction), 4 resources, 3 prompts discovered cleanly over stdio. |
| `colab-mcp` (`mcp-colab`) Live WebSocket & Colab Browser Tab | **BLOCKED** | Executable verified and WebSocket security controls audited in code, but sandbox blocks `ws://localhost:0` bind (`PermissionError: [Errno 1] Operation not permitted`) and has no signed-in Chrome/Colab tab. |
| `MCPHub` Stdio Transport, Framing, Concurrency & Timeout Hardening | **VERIFIED** | Unbuffered `os.read()`, background stderr drain thread (>80KB stderr without deadlock), partial/chunked frames, malformed JSON tolerance, 128KB payloads, trailing non-newline EOF flush, 4x concurrent calls, strict `tools/call` timeout child kill (`~1.5s`). |
| Native Swift `MCPToolBridge` & `IntegrationsView` Lifecycle Controls | **VERIFIED (Build & Unit Tests)** / **BLOCKED (GUI)** | Compiled clean (`arm64` release), 13/13 Swift `--unit-tests` passed, live status pills + Connect/Disconnect/Restart/Approve/Remove + `applicationWillTerminate` cleanup implemented; live GUI interaction/screenshots blocked in headless sandbox. |
| Security & Anti-Spoofing Boundaries | **VERIFIED** | `0o600` config permissions, absolute paths, Python `-I` isolated mode, shell-wrapper rejection, audit log secret redaction, 60s `args_sha256`-bound approval tokens, SHA-256 bearer-derived `client_id` ignoring forged `X-Studio-Client`. |
| End-to-End Performance Benchmarks (N=10 cycles) | **VERIFIED** | Measured P50/P95 across discovery, resource read, prompt fetch, and safe tool calls (all P95 <= 160 ms; shuttrr sync p95 = 160.0 per evidence JSON — QA3-004 correction). |

---

## 2. Database Schema-Version Investigation (`user_version=0` vs Schema v16)

- **Initial Phase 3 Audit State**:
  - `registry/studio.db`: `PRAGMA user_version = 0`, `PRAGMA integrity_check = ok`, 36 tables.
  - `candidate/registry/studio.db`: `PRAGMA user_version = 0`, `PRAGMA integrity_check = ok`, 19 tables (QA3-007 correction).
- **Mechanism Found**:
  - `integrations/core/schema.py` (`ensure_schema(db_path)`) and `scripts/studio_schema_canonical.sql` both use `PRAGMA user_version = 16` as the canonical schema version mechanism, creating tables additively with `CREATE TABLE IF NOT EXISTS`.
  - Earlier databases created before `ensure_schema()` ran on them remained at `PRAGMA user_version = 0` even when tables existed.
- **Observed Side Effect (Reported Transparently)**:
  - During `P3-18`, `integrations/nextgen_cli.py mcp-seed` was invoked with `AI_STUDIO_DB=<tmp>`. Because `integrations/nextgen_cli.py` instantiates `MCPHub()` with its default canonical DB path (`registry/studio.db`) rather than reading `AI_STUDIO_DB`, `ensure_schema()` ran additively on `registry/studio.db`, advancing its `PRAGMA user_version` from `0` to `16` (tables: 36 -> 41, `PRAGMA integrity_check = ok`, zero data loss).
  - `candidate/registry/studio.db` remains at `user_version = 0`, `integrity_check = ok`, 19 tables.
  - Shared artifact directories remain untouched: `reports/evals/` (12 files), `reports/mlflow_bundles/` (6 files).

---

## 3. Code Changes Implemented in Phase 3

1. **`integrations/mcp/hub.py`**:
   - Rewrote `_stdio_rpc_batch` to use unbuffered binary `os.read()` with a background `stderr` drain thread (eliminating >64KB stderr pipe deadlocks), `EINTR` retry, trailing non-newline EOF frame flush, 150 ms optional-method grace window (preserving strict `tools/call` timeout + child process kill), and tail-of-stderr error reporting (`stderr[-400:]`) so root-cause exceptions are not obscured by startup warnings.
   - Added first-class `read_resource(server_id, uri)` and `get_prompt(server_id, name, arguments=None)` methods with audit logging.
2. **`native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift`**:
   - Hardened `MCPStdioClient.isRunning()` to verify `running && (process?.isRunning ?? false)` so exited child processes are never misreported as connected.
   - Added `negotiatedProtocolVersion`, `resources()`, `prompts()`, `MCPResourceSpec`, `MCPPromptSpec`, `MCPServerRuntimeStatus`.
   - Added `isConnected(_:)`, `statusSnapshot(for:)`, `connect(_:)`, `restart(_:)`, and `stopAll()` to `MCPToolBridge`.
3. **`native/AIStudio/Sources/AIStudio/Features/ManagementViews.swift`**:
   - Updated `IntegrationsView` with `mcpServerRow(_:)` displaying live `CONNECTED` / `DISCONNECTED` / `ERROR` status pills, negotiated protocol version, capability counts (`X tools · Y res · Z prompts`), inline error banners, and **Connect / Disconnect**, **Restart**, **Approve / Revoke**, and **Remove** controls.
4. **`native/AIStudio/Sources/AIStudio/App/AIStudioApp.swift`**:
   - Added `AIStudioAppDelegate` (`NSApplicationDelegateAdaptor`) invoking `MCPToolBridge.shared.stopAll()` and `ColabMCPClient.shared.stop()` in `applicationWillTerminate` to prevent orphaned MCP subprocesses on quit.
5. **`tests/test_mcp_phase3.py`**:
   - Added 20-check end-to-end Phase 3 verification and evidence generation suite writing to `reports/mcp_phase3_acceptance/` and `docs/integrations/AI_STUDIO_MCP_PHASE3_TOOL_MATRIX.csv`.

---

## 4. Discovered MCP Server Inventory

Source: `reports/mcp_phase3_acceptance/server_discovery.json`

| Server ID | Name | Protocol Version | Tools | Resources | Prompts | Discovery Latency | Status |
|---|---|---|---:|---:|---:|---:|---|
| `mcp-local-studio` | `local-ai-studio` | `2026-07-28` | 36 | 4 | 3 | 101.58 ms | **VERIFIED** |
| `mcp-shuttrr` | `shuttrr` | `2025-06-18` | 20 | 0 | 0 | 147.96 ms | **VERIFIED** |
| `cli-ai-studio` | `ai-studio` (root CLI) | `2026-07-28` | 31 | 4 | 3 | 114.45 ms | **VERIFIED** |
| `mcp-colab` | `colab-mcp` | N/A (blocked) | 0 (sandbox) | 0 | 0 | N/A | **BLOCKED** |

### Colab MCP Technical Audit (`colab_mcp/websocket_server.py`)
- Binds `ws://localhost:0` with `subprotocols=["mcp"]`, strict browser origin allowlist (`https://colab.research.google.com`, `https://colab.google.com`), per-session `secrets.token_urlsafe(16)` pairing token, and single-client `asyncio.Lock`.
- Fails cleanly in sandbox with `PermissionError: [Errno 1] Operation not permitted` because local socket binding is restricted under `RequiresNetworkAccess=false`. Requires owner-side live execution (see `AI_STUDIO_MCP_OWNER_ACCEPTANCE.md`).

---

## 5. Measured Performance (N=10 Repeated Cycles)

Source: `reports/mcp_phase3_acceptance/performance_metrics.json`

| Operation | Iterations | P50 | P95 |
|---|---:|---:|---:|
| `local-ai-studio` discovery/sync | 10 | 100.0–102.0 ms | 106.0 ms |
| `shuttrr` discovery/sync | 10 | 141.0 ms | 160.0 ms |
| `resources/read(studio://openapi)` | 10 | 95.0 ms | 106.0 ms |
| `prompts/get(diagnose_studio)` | 10 | 95.0 ms | 113.0 ms |
| `shuttrr` `download_model(confirm=false)` | 10 | 136.0 ms | 143.0 ms |

---

## 6. Automated Regression & Verification Matrix

| Suite | Result | Notes |
|---|---|---|
| Swift `AI Studio 1.5.35-phase3.app --unit-tests` | **13/13 PASS** | Ad-hoc signed `arm64` release binary |
| `tests/compute_scheduler_test.py` | **PASS** | Baseline intact |
| `tests/deep_regression_test.py` | **PASS** | Baseline intact |
| `tests/test_nextgen_integrations.py` | **30/30 PASS** | Baseline intact |
| `tests/test_kaggle_gpu_pipeline.py` | **11/11 PASS** | Baseline intact |
| `tests/test_qa_remediation.py` | **13/13 PASS** | Baseline intact |
| `tests/test_central_platform.py` | **35/35 PASS** | In-process HTTP/1.1 wire |
| `tests/test_phase2_platform.py` | **11/11 PASS** | Phase 2 Central Platform contract |
| `tests/test_mcp_connectivity.py` | **12/12 PASS** | Phase 2 MCP connectivity |
| `tests/test_mcp_phase3.py` | **20/20 PASS** | New Phase 3 E2E + framing + security + perf |
| `tests/calc_cases.py` | **32/41 (BLOCKED env)** | 9 unit/symbolic cases require `pint`/`sympy` not installed in default `python3` |

---

## 7. Evidence Manifest (`reports/mcp_phase3_acceptance/SHA256SUMS.txt`)

- `mcphub_lifecycle.json`
- `performance_metrics.json`
- `security_audit.json`
- `server_discovery.json`
- `tool_execution_matrix.csv`
- `tool_inventory.json`
