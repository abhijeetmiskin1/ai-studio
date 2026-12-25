# Phase M — 04 Security Acceptance

**Status:** **PASS (Core Gateway & Native Security Controls Verified)** with one explicitly disclosed residual scope exception (`ColabMCPClient.swift`).

## 1. End-to-End Execution Path Verification

`ChatRuntime.swift:885` -> `MCPToolBridge.swift` -> `APIClient.executeToolViaGateway` -> `POST /api/v1/tools/execute` (`v1_routes.py`) -> `ToolGateway.execute_tool` (`gateway.py`) -> `MCPHub.call_tool` (`hub.py`) -> MCP server -> dual durable SQLite audit (`agent_tool_executions` + `mcp_audit_log`).

| Security Control | Verification Result | Evidence |
|---|---|---|
| Zero direct `client.call(` in `actor MCPToolBridge` | **PASS** | `L-SEC-09`, `SWIFT-13a..13d`, source audit |
| Bearer auth (`401`), `X-Studio-Request: 1` (`403`), `compute:execute`/`master` scope (`403`) | **PASS** | `L-SEC-01`, `L-SEC-02`, `L-SEC-03` |
| No HTTP `approved_once=True` bypass (`approved_once=False` hardcoded) | **PASS** | `L-SEC-04`, `qa_g2_001` |
| Token-bound approval (`server_id`, `tool_name`, `args_sha256`, 60s TTL, constant-time HMAC compare) | **PASS** | `L-SEC-05`, `L-SEC-06`, `qa_g2_001` |
| Single-use atomic replay rejection under concurrency | **PASS** | `L-SEC-07`, `L-SEC-11` (5 threads -> 1x `200`, 4x `409`), `qa_g2_001` (8 threads x 10 iters -> 10/80) |
| Cancellation does not burn approvals or bypass limits | **PASS** | `qa_g2_002_failure_timeout_cancel_and_audit_reservation_fail_closed` |
| Atomic SQLite `BEGIN IMMEDIATE` sliding-window rate limits | **PASS** | `L-SEC-08`, `qa_g2_002` (4 threads x 100 iters = 200/200 exact; 10-thread cross-instance) |
| Fail-closed audit reservation (`AUDIT_WRITE_FAILURE` -> 0 dispatches) | **PASS** | `qa_g2_002` |
| Anti-spoof server-generated `X-Request-Id` | **PASS** | `L-SEC-12` |
| Secret redaction in logs, stderr, and `args_redacted_json` | **PASS** | `L-SEC-06`, `SWIFT-2b`, `SWIFT-8e`, `SWIFT-10b`, `SWIFT-12m` |
| Filesystem / SQLite / SSRF / Shell boundaries | **PASS** | `test_phase_d_security_redteam.py` (10/10), `test_phase_g1_mcp_gateway.py` (14/14), `raw/09_mcp_and_plugin_isolated_e2e.txt` (`PATH_OUTSIDE_JAIL`, `UNHARDENED_OR_DEPRECATED_PLUGIN`) |
| Protocol negotiation fail-closed on unsupported versions | **PASS** | `L-MCP-06` (`UNSUPPORTED_PROTOCOL_VERSION`) |

## 2. Direct Swift `Process()` & `tools/call` Audit (13 Sites)

All 13 `Process()` call sites in `native/AIStudio/Sources/` were audited:
- **`MCPToolBridge.swift:95` (`MCPStdioClient`):** Used only for capability discovery (`sync()`/`tools()`/`resources()`/`prompts()`); `actor MCPToolBridge.call(...)` never invokes `client.call(...)`.
- **`ColabMCPClient.swift:129,224,242` (Disclosed Scope Exception):** Stateful browser-pairing bridge to `colab-mcp` (`open_colab_browser_connection` owns an ephemeral localhost WebSocket port and pairing token). Separate from Chat/Agent tool dispatch; not routed through `ToolGateway`. Risk profile: bounded to explicit user button clicks inside `ColabComputeView.swift`, no model-driven arbitrary invocation.
- **`PluginModels.swift:174`, `NextGenClient.swift:167`:** Invoke `integrations/nextgen_cli.py` with fixed argv arrays (never `shell=True`).
- **`ServiceManager.swift:18`, `KaggleClient.swift:33`, `ColabClient.swift:41,99`, `ComputeClient.swift:408`, `HostedChatClient.swift:290`, `TrainingStudioView.swift:157,398`, `RemediationUnitTests.swift:355`:** Fixed-executable local service/CLI wrappers or unit tests; no arbitrary shell-string execution from LLM output.
