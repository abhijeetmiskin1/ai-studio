# Phase L — 02 PK-SEC-001 Security Architecture

**Finding:** `PK-SEC-001` (P1 — Swift UI direct MCP execution bypassed Python `ToolGateway`)  
**Status:** Remediated for all `MCPToolBridge` chat/agent tool dispatches; verified via isolated HTTP adversarial and concurrency tests (`L-SEC-01..12`) and native Swift unit tests (`SWIFT-13a..13d`).

## 1. Root Cause Recap

Prior to Phase L, `ChatRuntime.swift:885` called `MCPToolBridge.shared.call(name, args: args)`, which checked only local in-memory `server.enabled && server.approved` flags and invoked `client.call(...)` directly over stdio or HTTP. That path bypassed Python `ToolGateway` (`integrations/agent/gateway.py`) and `MCPHub` (`integrations/mcp/hub.py`), skipping cryptographic token-bound single-use approvals, atomic SQLite sliding-window rate limits, dual durable SQLite audit logging (`agent_tool_executions` and `mcp_audit_log`) with secret redaction, and server-generated request correlation IDs.

## 2. Remediated Execution Pipeline

1. **Swift UI Entry (`ChatRuntime.swift:885`)** calls `MCPToolBridge.shared.call(...)`.
2. **Swift Bridge (`MCPToolBridge.swift`)** no longer executes `client.call(...)` directly; it delegates to `APIClient.shared.executeToolViaGateway(...)`.
3. **Swift API Client (`APIClient.swift`)** sends `POST /api/v1/tools/execute` with the authenticated Studio token, `X-Studio-Request: 1`, and JSON payload (`tool_name`, `args`, optional `approval_id`, `approval_token`, `session_id`, `timeout_s`).
4. **Python v1 Route (`integrations/platform/v1_routes.py::_handle_tools_execute`)** enforces:
   - Bearer authentication (`401` on missing/invalid token).
   - `X-Studio-Request: 1` header check (`403` on missing).
   - `compute:execute` or `master` scope (`403 MISSING_SCOPE`).
   - Authoritative server-generated `X-Request-Id` (`req_<16-hex>`), ignoring any caller-supplied request ID.
   - Input validation (`400` on empty/invalid `tool_name` or non-object `args`).
   - Hardcoded `approved_once=False` passed to `ToolGateway.execute_tool(...)` so HTTP callers cannot bypass cryptographic approval tokens.
5. **Central Gateway & Hub (`ToolGateway` + `MCPHub`)** enforce policy intersection (`403`), cryptographic single-use token-bound approval (`202 APPROVAL_REQUIRED` / `409 APPROVAL_REPLAY_OR_INVALID`), atomic SQLite `BEGIN IMMEDIATE` sliding-window rate limiting (`429 RATE_LIMIT_EXCEEDED`), fail-closed dual SQLite audit logging with secret redaction, and subprocess dispatch (`200 OK`).

## 3. Production Bug Discovered & Fixed During Verification

Live-isolated HTTP testing revealed that `integrations/platform/v1_routes.py:556` originally called non-existent `self._get_gateway().execute(...)` instead of `self._get_gateway().execute_tool(...)`, raising `AttributeError` on every call. The fix corrected the method call and hoisted top-level `approval_id`, `approval_token` (from `approval_request`), and `activity_id` (from `execution_id`) to match `APIClient.swift`'s `GatewayToolExecutionResult` decoder.

## 4. Swift Call-Graph Audit & Explicit Scope Boundary

| Call Site | File & Line | Transport | Routed Through `ToolGateway`? | Notes |
|---|---|---|---|---|
| Chat / Agent MCP tool dispatch | `ChatRuntime.swift:885` -> `MCPToolBridge.swift` | `APIClient.executeToolViaGateway` -> `POST /api/v1/tools/execute` | **YES (100%)** | Zero direct `client.call(` in `actor MCPToolBridge`. Enforced by `L-SEC-09` and `SWIFT-13a..13d`. |
| Colab browser-pairing bridge | `ColabComputeView.swift:259` -> `ColabMCPClient.swift:224,242` | Direct stdio `tools/call` to `colab-mcp` | **NO (Intentional / Residual Scope Boundary)** | Dedicated Colab GPU compute pairing UI, separate from general chat/agent MCP tool dispatch. Documented transparently for future hardening if desired. |
