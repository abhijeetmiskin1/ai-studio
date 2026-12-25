# Phase L — 03 PK-SEC-001 Adversarial & Concurrency Tests

**Test Suite:** `tests/test_phase_l_release_blockers.py` (`L-SEC-01` through `L-SEC-12`) + `native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift` (`SWIFT-13a` through `SWIFT-13d`)  
**Execution Evidence:** `raw/phase_l_tests_standalone.txt`, `raw/swift_unit_tests_1_7_0.txt`  
**Result:** **12/12 Python HTTP adversarial/concurrency tests PASS**, **4/4 Swift native gateway-routing tests PASS** (within 46/46 total Swift unit tests).

## 1. Python HTTP Gateway Adversarial & Concurrency Matrix

All tests execute against an isolated live-bound `ThreadingHTTPServer` (`studio_api.py` + `v1_routes.py` + `ToolGateway` + `MCPHub`) backed by a temporary SQLite database and a local mock stdio MCP server (`mcp-sec-test` exposing `echo_secret`), with a call-counter file proving zero subprocess dispatch on every rejected request.

| Test ID | Attack / Control Scenario | Expected Outcome | Observed Result |
|---|---|---|---|
| `L-SEC-01` | Unauthenticated `POST /api/v1/tools/execute` | HTTP `401`, 0 dispatches | **PASS** (`http=401`, `dispatches=0`) |
| `L-SEC-02` | Authenticated call missing `X-Studio-Request: 1` | HTTP `403`, 0 dispatches | **PASS** (`http=403`, `dispatches=0`) |
| `L-SEC-03` | Token with `status:read` only (lacks `compute:execute`) | HTTP `403` `MISSING_SCOPE`, 0 dispatches | **PASS** (`http=403`, `dispatches=0`) |
| `L-SEC-04` | Caller sends `"approved_once": true` over HTTP for approval-gated tool | Ignored; HTTP `202` `APPROVAL_REQUIRED` with minted `approval_id`/`approval_token`, 0 dispatches | **PASS** (`http=202`, `code=APPROVAL_REQUIRED`, `dispatches=0`) |
| `L-SEC-05` | Forged `approval_token` AND valid token with mutated `args` | HTTP `409` for both, 0 dispatches | **PASS** (`bad_tok=409`, `mut_arg=409`, `dispatches=0`) |
| `L-SEC-06` | Valid minted `(approval_id, approval_token)` with matching `args` | HTTP `200`, 1 dispatch, correlated `X-Request-Id` in `agent_tool_executions` + `mcp_audit_log`, secret redacted in `args_redacted_json` | **PASS** (`http=200`, dual SQLite rows verified, secret redacted) |
| `L-SEC-07` | Sequential replay of consumed `(approval_id, approval_token)` | HTTP `409` `APPROVAL_REPLAY_OR_INVALID`, dispatch count remains `1` | **PASS** (`http=409`, `exec_count=1`) |
| `L-SEC-08` | Rate limit (`max_calls_per_min=2`, 3rd call) + policy `deny` | 2nd call `200`, 3rd call `429`, denied policy `403` | **PASS** (`rl2=200`, `rl3=429`, `deny=403`) |
| `L-SEC-09` | Static audit of `actor MCPToolBridge` in `MCPToolBridge.swift` (comments stripped) | Zero direct `client.call(` calls; routes via `executeToolViaGateway` | **PASS** |
| `L-SEC-10` | Empty `tool_name`, unknown MCP tool, non-dict `args` | HTTP `400` on all three, 0 dispatches | **PASS** (`bad_id=400`, `unk=400`, `bad_args=400`) |
| `L-SEC-11` | **5-thread concurrent approval replay race** (`threading.Barrier(5)`) | Strictly `1x 200` and `4x 409`, subprocess dispatch delta strictly `1` | **PASS** (`statuses=[200, 409, 409, 409, 409]`, `delta=1`) |
| `L-SEC-12` | Caller sends spoofed `X-Request-Id: spoofed-attacker-id` | Server ignores spoofed header, generates `req_<hex>`, and records server ID in SQLite | **PASS** (`rid=req_3ed115acfa9cfc07`) |

## 2. Native Swift Unit Tests (`AI Studio 1.7.0.app --unit-tests`)

Verified against `native/AIStudio/build/AI Studio 1.7.0.app/Contents/MacOS/AIStudio` (SHA-256 `d7879ff1649ecb4370636f5934ad1780d5ac113a46294208999b19a434b8fd94`):

| Test ID | Assertion | Result |
|---|---|---|
| `SWIFT-13a` | `APIClient.executeToolViaGateway` request body serialization and `X-Studio-Request` header contract | **PASS** |
| `SWIFT-13b` | HTTP `202` `APPROVAL_REQUIRED` decoding (`approval_id`, `approval_token`) | **PASS** |
| `SWIFT-13c` | HTTP `403` / `409` / `429` structured gateway error decoding | **PASS** |
| `SWIFT-13d` | `MCPToolBridge` routes tool execution through gateway rather than direct stdio | **PASS** |

## 3. Environment & Scope Notes

- All 12 Python tests ran in an isolated temporary database and isolated loopback HTTP port; the host's canonical `registry/studio.db`, `candidate/registry/studio.db`, and Dec-8 running API daemon (`:17802`) were not modified.
- `ColabMCPClient.swift` is explicitly outside `MCPToolBridge` and is not tested as a `ToolGateway`-routed path (documented in `02_PK_SEC_001_SECURITY_ARCHITECTURE.md`).
