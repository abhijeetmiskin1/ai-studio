# AI-to-MCP Routing, Selection & Multi-Step Workflow Audit

## 1. Intent Routing & Negative Conceptual Filtering (VERIFIED)
- **Evidence:** `tests/test_phase_e1_intent_routing.py` executed cleanly (`59 passed, 0 failed`, `rc=0`, DB-unchanged).
- Covers 37/37 intent-routing cases (19/19 positive natural-language tool routing + 18/18 negative conceptual CS questions that must NOT trigger tools) and 4/4 natural-language gateway E2E flows.

## 2. Critical AI-to-MCP Dispatch Gap (CONFIRMED DEFECT)
We ran an isolated temp-DB reproduction (`MCPHub.seed_local_servers()` -> `hub.sync_server("mcp-local-studio")` -> `ToolGateway.discover_tools()` -> `ToolGateway.execute_tool()`):
- `hub.sync_server("mcp-local-studio")`: **SUCCEEDED** (`protocol_version: "2026-07-28"`, `36 tools`, `4 resources`, `3 prompts`, `118 ms`).
- `gw.discover_tools(only_enabled=False)`: **ADVERTISED** all 36 tools as `mcp__mcp-local-studio__<tool_name>` with `enabled: true, available: true`.
- `gw.execute_tool("mcp__mcp-local-studio__analyze_image", {})`: **FAILED** with:
  ```json
  {
    "ok": false,
    "code": "UNKNOWN_TOOL",
    "error": "Tool 'mcp__mcp-local-studio__analyze_image' is not registered in the Unified Tool Gateway",
    "audit_recorded": true
  }
  ```
- **Root Cause:** `integrations/agent/gateway.py` line 393 checks `spec = BUILTIN_TOOL_DEFS.get(tool_name)` and has **zero fallback** to `MCPHub.call_tool()`. Any AI agent relying on `ToolGateway` can discover `mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`, or any future external MCP server, yet **100% of calls to those tools fail with `UNKNOWN_TOOL`**.

## 3. Broken Multi-Step Workflows Inside `ToolGateway`
1. **SQLite Schema-to-Query Workflow (Incomplete):** A model can call `sqlite_list_tables` and `sqlite_query_readonly`, but `sqlite_describe_table` is omitted from `BUILTIN_TOOL_DEFS`, forcing the model to guess column names or issue `PRAGMA` (which `sqlite_query_readonly` blocks!).
2. **Browser Session Workflow (Broken):** `browser_navigate` requires a `session_id`, yet `browser_open_session` and `browser_close_session` are omitted from `BUILTIN_TOOL_DEFS` — and even with a session, `browser_navigate` always fails (`BROWSER_RUNTIME_BLOCKED` / `BROWSER_ENGINE_NOT_WIRED`).
3. **GitHub Triage Workflow (Incomplete):** `github_repo_info`, `github_read_file`, and `github_list_releases` are in `BUILTIN_TOOL_DEFS`, while `github_list_issues` and `github_list_commits` are omitted.
4. **Web Link-Crawl Workflow (Incomplete):** `fetch_url` is in `BUILTIN_TOOL_DEFS`, while `extract_links` is omitted.
5. **Local Platform / Media Workflows (Blocked by Dispatch Gap + Offline Sandbox):** All 36 `mcp-local-studio` tools and 20 `mcp-shuttrr` tools cannot be executed through `ToolGateway` due to the `UNKNOWN_TOOL` bug, and live execution is additionally blocked by loopback EPERM in the sandbox.

## 4. What Works Well in AI-to-Tool Execution
- **Schema Validation:** `validate_arguments()` validates required keys, primitive types, enums, and numeric min/max bounds before execution.
- **Duplicate Suppression:** Within a single `request_id`, identical `(request_id, tool_name, args_sha256)` calls are deduplicated cleanly (`deduplicated: true`).
- **Provenance Extraction:** `extract_provenance()` generates structured `source_id`, `canonical_url`, `retrieved_at`, `retrieval_method`, and `content_sha256` records for `web_search`, `news_search`, `fetch_url`, and `github_*`.
- **Durable Audit Logging:** Every execution and rejection (including `UNKNOWN_TOOL`, `PERMISSION_DENIED`, `APPROVAL_REQUIRED`, `PLUGIN_DISABLED`) is recorded in `agent_tool_executions` with redacted arguments.
