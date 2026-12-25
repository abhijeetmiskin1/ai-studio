# AI Studio 1.7.0 — Phase E Browser Architecture Reconciliation (`QA-MCP-003`)

**Date:** 2026-12-10  
**Status:** `VERIFIED` (architecture, catalogue, gateway, SSRF, and truthful lifecycle states) | `BLOCKED` (live Playwright Chromium navigation in sandbox — `node`/`npx`/`playwright` absent)

## 1. Root Cause Identified by Independent QA (`QA-MCP-003`)
Independent read-only MCP QA (`reports/claude_mcp_independent_qa/CLAUDE_MCP_QA_FINAL_REPORT.md`) identified a 3-way architectural mismatch:
1. `integrations/plugins/catalogue.json` listed only the external Node-based `playwright-browser-official` plugin and omitted the first-party native `studio-browser` MCP server (`integrations/mcp/servers/browser_mcp.py`).
2. `integrations/agent/gateway.py` mapped `browser_navigate` to `playwright-browser-official` even though its handler invoked `browser_mcp._MANAGER.navigate(...)`, causing a plugin-ID / permission-enforcement split whenever `studio-browser` was installed.
3. `browser_mcp.py` needed an explicit machine-readable `lifecycle_state` field distinguishing `browser_runtime_unavailable` (no Node/npx/Python Playwright installed) from `engine_not_wired` (runtime present, but session manager does not fake live Chromium navigation — `PD-QA-002`).

## 2. Reconciled Architecture
- **Catalogue (`integrations/plugins/catalogue.json`)**: Registered `studio-browser` as a `verified_native` stdio MCP server (`python3 integrations/mcp/servers/browser_mcp.py`) declaring `browser_reading`, `browser_navigation`, and `browser_interaction` permissions, alongside `playwright-browser-official` (`official_external`, `npx -y @playwright/mcp@latest --headless`). Total curated catalogue entries: **11**.
- **Gateway (`integrations/agent/gateway.py`)**: Mapped both `browser_status` (`browser_reading`) and `browser_navigate` (`browser_navigation`) to `plugin_id: "studio-browser"`. Verified 100% alignment between `ToolGateway.BUILTIN_TOOL_DEFS` and `catalogue.json` (`CON-01`..`CON-04`).
- **Truthful Execution Engine (`integrations/mcp/servers/browser_mcp.py`)**:
  - `detect_browser_backend()` emits `lifecycle_state`:
    - `"browser_runtime_unavailable"` when `node`+`npx` and Python `playwright` are absent.
    - `"engine_not_wired"` when a browser runtime is present on PATH (`PD-QA-002` — session manager validates SSRF and tracks ephemeral sessions, never fabricates DOM navigation).
  - SSRF validation (`validate_external_url`) executes **before** runtime/engine checks (`CON-06`: loopback URL returns `SSRF_BLOCKED_IP`).
  - Public URLs fail honestly with `BROWSER_RUNTIME_BLOCKED` (in this sandbox) or `BROWSER_ENGINE_NOT_WIRED` (when Node/Playwright is present), leaving active tab state untouched (`CON-07`, `A5b`).

## 3. Verification Evidence
- `CON-01`..`CON-07` in `PHASE_E_REGISTRY_CONSISTENCY_RESULTS.csv`: **7/7 VERIFIED**.
- `CON-MCP-studio-browser`: live stdio JSON-RPC `initialize` + `tools/list` via `MCPHub.sync_server("studio-browser")` returned **4 tools** (`browser_status`, `browser_open_session`, `browser_navigate`, `browser_close_session`).
- `A5` & `A5b` in `test_abc_plugin_agent_ecosystem.py`: **VERIFIED**.
- Live Chromium navigation via `@playwright/mcp`: **`BLOCKED`** (requires `node` 20+ / `npx` and outbound network outside sandbox).
