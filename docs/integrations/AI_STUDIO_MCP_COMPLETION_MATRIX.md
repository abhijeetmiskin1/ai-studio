# AI Studio — MCP Integration Completion Matrix

**Date:** 2026-12-09  
**Candidate Build:** `native/AIStudio/build/AI Studio 1.5.35.app` (`arm64`, ad-hoc signed, SHA-256 `ae9511c4acb70b2ad299d0418b96623981d4ae3d17fbc456fe8c35b6305f93fc`)  
**Scope:** Both MCP stacks — Native Swift (`MCPRegistry` + `MCPToolBridge` + `ColabMCPClient` + `IntegrationsView`) and Python Backend (`MCPHub` + `integrations/mcp/candidate/studio_mcp.py` + `integrations/mcp/studio_mcp.py` + `integrations/mcp/shuttrr_mcp.py` + `colab-mcp`)

---

## 1. Connected Local MCP Server Fleet

All 3 local MCP servers are registered with absolute executable paths and `"approved": true` in `candidate/config/mcp_servers.json` (`0600`), mirrored in `integrations/mcp/mcp-config.json`, and seedable into SQLite via `python3 integrations/nextgen_cli.py mcp-seed` / `mcp-sync-all`.

| Server ID | Name | Executable & Args | Protocol | Capabilities Verified | Status |
|---|---|---|---|---|---|
| `mcp-local-studio` | `local-ai-studio` | `/usr/bin/python3 -I .../integrations/mcp/candidate/studio_mcp.py` | `2026-07-28` (`server/discover`), `2025-11-25`, `2025-06-18`, `2024-11-05` | **36 tools** (including 9 Phase 2 Central Platform v1 tools + 5 Compute Fabric tools), **4 resources** (`studio://status`, `studio://models`, `studio://providers`, `studio://openapi`), **3 prompts** (`diagnose_studio`, `route_task`, `audit_requests`) | **VERIFIED** (`MCP-6`, `MCP-7`, `MCP-10`, `MCP-11`) |
| `mcp-shuttrr` | `shuttrr` | `/usr/bin/python3 -I .../integrations/mcp/shuttrr_mcp.py` | `2025-11-25` / `2024-11-05` | **20 tools** (`shutter.mcp_server`, stdlib-only zero-dependency bridge) | **VERIFIED** (`MCP-8`) |
| `mcp-colab` | `colab-mcp` | `.../candidate/environments/mcp/colab-mcp/bin/colab-mcp -l .../candidate/logs/colab-mcp` | FastMCP stdio + local browser WebSocket (`::1:0`) | Binary executable, log directory `candidate/logs/colab-mcp/` provisioned, `ColabMCPClient.swift` hardened | **PARTIAL** (`MCP-12`: binary & config ready; live WebSocket attach requires interactive desktop session with loopback socket permission & signed-in Colab browser tab) |
| *(root CLI)* | `ai-studio` | `/usr/bin/python3 -I .../integrations/mcp/studio_mcp.py` | `2026-07-28` + `2025-11-25` + `2025-06-18` + `2024-11-05` | **31 tools** (all 9 Phase 2 Central Platform v1 tools + core studio tools), **4 resources**, **3 prompts**, default port `17802` (`AI_STUDIO_PORT`) | **VERIFIED** (`MCP-9`) |

---

## 2. MCP Capability & Remediation Matrix

| Capability | Native Swift Stack | Python `MCPHub` Stack | Verification Evidence | Status |
|---|---|---|---|---|
| **Stdio Transport & Framing** | `MCPStdioClient` & `ColabMCPClient` (newline-framed `Data` chunk buffering, background `stderr` drain, `SIGTERM -> SIGKILL` cleanup + waiter release) | `MCPHub._stdio_rpc_batch` (unbuffered binary `Popen(..., bufsize=0)` + `select.select` + `os.read()`, process-group `SIGTERM -> SIGKILL`, 150ms grace window for optional methods) | `SWIFT-4`, `test_nextgen_integrations.py` 2c/2d/2i, `test_mcp_connectivity.py` `MCP-6..11` | **VERIFIED** |
| **Streamable HTTP Transport** | Delegated to `MCPHub` | `MCPHub._http_rpc` (loopback HTTP or HTTPS only; SSE + JSON parsing) | `test_nextgen_integrations.py` + `_validate_endpoint_url` | **VERIFIED** |
| **Dual-Era Protocol Handshake** | `initialize` (`2025-06-18`) + `notifications/initialized` | `2026-07-28` (`server/discover`) with automatic fallback to `2025-11-25` (`initialize` + `notifications/initialized`) | `SWIFT-4`, `test_nextgen_integrations.py` 2c/2d, `MCP-6`, `MCP-8`, `MCP-9` | **VERIFIED** |
| **Tools, Resources & Prompts** | `MCPToolBridge.sync()` / `resync(_:)` (evicts dead clients on failure, surfaces `lastError(for:)` in `IntegrationsView`) | `MCPHub.sync_server()` populates `mcp_capabilities` for `tool`, `resource`, and `prompt`; `studio_mcp.py` serves `resources/read` & `prompts/get` | `SWIFT-3a`, `test_qa_remediation.py`, `MCP-6..11` | **VERIFIED** |
| **Phase 2 Central Platform v1 Tools** | Exposed to Chat/Developer via `mcp__local-ai-studio__<tool>` | `list_unified_models`, `list_providers`, `model_detail`, `route_model`, `switch_model`, `list_assets`, `verify_asset`, `list_requests`, `list_devices`, `unload_model(force)`, `input_asset_id` media args | `MCP-7`, `test_central_platform.py` (35/35), `test_phase2_platform.py` (11/11) | **VERIFIED** |
| **Resilient Scope Discovery** | `IntegrationsView` checks `candidate/config/mcp_client_token` before legacy path | Fixed sticky empty `_SCOPES` cache + 3s `/api/whoami` timeout; `tools/list` returns full catalog offline while `tools/call` still enforces live bearer token & scopes | `MCP-6`, `MCP-7`, `MCP-9` | **VERIFIED** |
| **Explicit Approval Gate & Audit** | Default `approved = false`; `MCPToolBridge.call()` blocks unapproved servers; `MCPRegistry` writes `0o700`/`0o600` atomically | Community servers default `approved = 0`; unconfigured tools return `202 pending_approval` with 60s `args_sha256`-bound token; mutated args rejected (`409`); secrets redacted in `mcp_audit_log` | `SWIFT-1a..1e`, `SWIFT-2a..2b`, `test_nextgen_integrations.py` 2a/2b/2e/2f/2g/2h | **VERIFIED** |
| **Automated Regression Suite** | 13/13 Native Swift unit tests (`AIStudio --unit-tests`) | 200/200 Python checks across 9 suites (`calc_cases` 41, `compute_scheduler` 31, `deep_regression` 16, `nextgen_integrations` 30, `kaggle_gpu_pipeline` 11, `qa_remediation` 13, `central_platform` 35, `phase2_platform` 11, `mcp_connectivity` 12) | **213/213 PASSED** (canonical `registry/studio.db` untouched: `user_version=0`, `integrity_check=ok`) | **VERIFIED** |
