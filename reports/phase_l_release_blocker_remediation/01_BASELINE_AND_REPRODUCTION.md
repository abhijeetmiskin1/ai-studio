# Phase L — 01 Baseline and Reproduction

**Recorded:** 2026-12-11 (Phase L-0 baseline before any Phase L edits)  
**Repository:** `/Users/abhijeetmiskin/AppData/Ai studio`  
**Branch:** `main`  
**HEAD Commit:** `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`)  
**Starting Evidence:** `reports/phase_k_independent_complete_product_review/` (verdict: `PARTIAL — CORE FUNCTIONALITY EXISTS, ACCEPTANCE INCOMPLETE`)

## 1. Protected File Baselines (SHA-256)

| File | Baseline SHA-256 | Policy |
|---|---|---|
| `registry/studio.db` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | Read-only; must match byte-for-byte after Phase L |
| `candidate/registry/studio.db` | `547151b1ae207be7d79aa3c6838c3cd879eee4558b56406aafc00adce0ce29be` | Read-only; logical identity & bytes preserved |
| `reports/phase_k_independent_complete_product_review/SHA256SUMS.txt` | `8c9cf325c5c4eaad945e0e40aef8020061f4acb651ba4c7fbbb5ea3ef06cb5b3` | Immutable Phase K audit manifest |

## 2. Release Blockers Reproduced & Root Causes Traced

### 2.1 `PK-SEC-001` (P1 — Security Boundary Bypass)
- **Observed Path:** `ChatRuntime.swift:885` (`executeTool`) calls `MCPToolBridge.shared.call(name, args: args)` (`MCPToolBridge.swift:603`).
- **Root Cause:** `MCPToolBridge.call(_:args:)` checks only local `server.enabled` and boolean `server.approved`, then dispatches `client.call(tool, args: args)` directly over stdio/HTTP and appends to an ephemeral in-memory `auditLog: [MCPAuditEntry]`. It completely bypasses Python `ToolGateway` (`integrations/agent/gateway.py`) and `MCPHub` (`integrations/mcp/hub.py`), skipping cryptographic token-bound approvals (`server_id + tool_name + args_sha256`, 60s TTL, atomic single-use consumption), atomic sliding-window rate limits, durable dual SQLite audit (`agent_tool_executions` + `mcp_audit_log`), correlation IDs, and fail-closed audit guarantees.
- **Scope Verified:** Grep across `native/AIStudio/Sources/` confirmed `ChatRuntime.swift:885` is the sole Swift UI call site for `MCPToolBridge.shared.call(...)`.

### 2.2 `PK-CAP-404` (P1 — API v1 Route Contract & Process Skew)
- **Observed Failure:** Running candidate API PID 1166 (started Dec 8 22:08 on `:17802`, untouched per preservation rules) returns HTTP 404 `{"ok":false,"error":"unknown path"}` on all `/api/v1/*` routes because it predates the Dec 10 v1 router (`"unknown v1 path"`).
- **Permanent Code Defects Found Beyond Process Skew:**
  1. `list_providers` & resource `studio://providers` (`integrations/mcp/candidate/studio_mcp.py:395,457` and `integrations/mcp/studio_mcp.py:324,386`) call `GET /api/v1/providers`, whereas `v1_routes.py:100` registers `GET /api/v1/models/providers`.
  2. `switch_model` (`studio_mcp.py:464`) calls `POST /api/v1/models/switch` with `target_model` in body, whereas `v1_routes.py:293` expects `POST /api/v1/models/{mid}/switch`.
  3. `verify_asset` (`studio_mcp.py:470`) calls `POST /api/v1/assets/{aid}/verify`, whereas `v1_routes.py:143` registers `GET /api/v1/assets/{aid}/verify`.
  4. `route_model` (`studio_mcp.py:462`) sends `{"task": ...}`, whereas `v1_routes.py:272` reads `body.get("task_type")`.
  5. `list_devices` (`studio_mcp.py:194`) is scoped `status:read`, whereas `GET /api/v1/devices` (`v1_routes.py:121`) required `master` or `devices:manage`, which would return 403 for the default candidate MCP token after API restart.

### 2.3 `PK-MCP-001` (P2 — DuckDuckGo MCP Protocol Negotiation)
- **Observed Error (`reports/phase_k_independent_complete_product_review/raw/ddg_probe.txt`):**
  `MCP handshake failed: {'code': -32022, 'message': 'connection is serving the 2026-07-28 protocol; the initialize handshake is not accepted', 'data': {'supported': ['2026-07-28'], 'requested': '2025-11-25'}}`
- **Root Cause:** `MCPHub._run_session()` (`integrations/mcp/hub.py:553-595`) and `PersistentStdioSession._ensure_started()` (`hub.py:145-184`) blindly pipelined `server/discover` (`2026-07-28`, id=1), `initialize` (`2025-11-25`, id=2), `notifications/initialized`, and follow-up calls in a single write batch without waiting for Stage 1 negotiation or adapting to `data.supported`. On a `2026-07-28`-only server, sending `initialize` with `2025-11-25` triggers `-32022`. Additionally, `integrations/plugins/catalogue.json` omitted `"2026-07-28"` from `duckduckgo-mcp.protocol_versions`.

### 2.4 `P4-10` (Test Environment-Assumption Defect)
- **Observed Failure (`tests/test_mcp_phase4.py:189-197`):** Asserts `colab_ev["classification"] == "BLOCKED"`, which passes only in sandboxes where `colab-mcp` cannot launch and fails on unrestricted hosts where `colab-mcp` legitimately syncs (`2025-11-25`, 1 tool, 449–837 ms) with `PARTIAL`.

### 2.5 Live Inference Acceptance
- **Status:** `BLOCKED — OWNER ACTION REQUIRED`. LM Studio (`:1234`) is OFF; per Phase L rules, LM Studio is NOT started and models are NOT loaded/unloaded during this phase. Reproducible owner acceptance plan is prepared in `11_OWNER_ACTIONS.md` and `10_FINAL_ACCEPTANCE_MATRIX.md`.

## 3. Completion Addendum (2026-12-11 — Final Phase L Freeze)

- **Baseline Preservation Verified:** Branch remains `main`, HEAD remains `df112617da5d16e1fc96e7cad2eceb5709fe63aa` (`df11261`), and all three protected SHA-256 digests (`registry/studio.db`, `candidate/registry/studio.db`, `reports/phase_k_independent_complete_product_review/SHA256SUMS.txt`) remain byte-for-byte identical after all Phase L remediation and 18-suite regression runs.
- **Additional Bugs Discovered & Fixed During Verification:**
  1. `integrations/platform/v1_routes.py`: `POST /api/v1/tools/execute` called non-existent `self._get_gateway().execute(...)` instead of `self._get_gateway().execute_tool(...)` and omitted top-level `approval_id`/`approval_token`/`activity_id` hoisting expected by `APIClient.swift`. Fixed and verified live-isolated (`L-SEC-01..12`).
  2. `integrations/mcp/hub.py`: Stage 1 `server/discover` probe needed a bounded timeout window (`min(1.5, max(0.3, timeout_s / 4.0))`, `terminate_on_timeout=False`) so legacy MCP servers that silently ignore unknown methods fall through to Stage 2 `initialize`; `_send()` also now drains child `stderr` on `BrokenPipeError`/`OSError`.
  3. `tests/test_mcp_phase4.py` & `tests/test_mcp_phase3.py`: `db_snapshot()` now opens WAL-mode `candidate/registry/studio.db` with `mode=ro&immutable=1` to avoid `-shm` writes in sandboxes; socket-block detection in `test_mcp_phase3.py` is now case-insensitive.
- **Transparent Scope Boundary Noted:** `ColabMCPClient.swift` (`ColabComputeView.swift:259`) still invokes `tools/call` directly on the dedicated `colab-mcp` browser-pairing bridge; general chat/agent MCP dispatch via `MCPToolBridge.swift` has zero direct `client.call(...)` and routes 100% through `POST /api/v1/tools/execute`.
- **Verification Results:** Phase L suite **29/29 PASS** (`tests/test_phase_l_release_blockers.py`), full 18-suite isolated regression **446/446 PASS** (`DB_PRESERVED: True`), and native `AI Studio 1.7.0.app --unit-tests` **46/46 PASS** (`SWIFT-13a..13d`).

