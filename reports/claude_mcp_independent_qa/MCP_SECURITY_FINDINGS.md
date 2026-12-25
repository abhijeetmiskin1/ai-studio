# Independent MCP Security Findings (Read-Only QA)

**Date:** 2026-12-10  
**Mode:** Strict Read-Only QA — Zero source modifications performed.

---

## Finding QA-MCP-001 — Intent Router Substring False-Positive Triggers Web Search on Ordinary CS Queries
- **Severity:** Medium
- **Affected Component:** `integrations/agent/runtime.py::classify_intent_and_route`
- **Reproducible:** Yes (100%)
- **Reproduction:** Call `LocalAgentRuntime.run("Explain what a binary search tree is.", ...)` with `studio-web-search` enabled.
- **Expected Behavior:** Ordinary conceptual CS question requires zero external tools (`needs_tools=False`, `selected_tools=[]`).
- **Actual Behavior:** `needs_tools=True` and `web_search` / `news_search` are selected because `"search"` matches as a raw substring inside `"binary search tree"`.
- **Evidence:** `UNIFIED_GATEWAY_RESULTS.csv` (`S1_ordinary_conversation`).
- **Security / Reliability Impact:** Exposes unnecessary external tool definitions to the model on ordinary chat turns, widening prompt-injection and unintended-egress surface.
- **Handoff Guidance:** Use word-boundary intent patterns or explicit verb+object phrases (e.g., `"search the web"`, `"search for"`, `"latest"`) rather than bare substring `"search"`.

---

## Finding QA-MCP-002 — `TOOL_OUT_OF_SCOPE` Rejections Are Not Persisted to `agent_tool_executions` Audit Table
- **Severity:** Medium
- **Affected Component:** `integrations/agent/runtime.py::LocalAgentRuntime.run` (`_run_one`)
- **Reproducible:** Yes (100%)
- **Reproduction:** Send `"Hello there!"` (`selected_tools=[]`) with a model returning an unsolicited `fs_read_file` tool call; then query `gateway.list_activity(request_id=res["request_id"])`.
- **Expected Behavior:** Tool execution is blocked with `TOOL_OUT_OF_SCOPE` **and** an audit record is persisted in `agent_tool_executions`.
- **Actual Behavior:** Execution is blocked (`blocked=True`, `code=TOOL_OUT_OF_SCOPE`), but `audit_rows_in_db=0` because `_run_one` returns before calling `ToolGateway`.
- **Evidence:** `UNIFIED_GATEWAY_RESULTS.csv` (`S7_scope_enforcement`).
- **Security Impact:** Prompt-injection attempts that trigger out-of-scope tool calls leave no persistent audit trail in the Activity DB.
- **Handoff Guidance:** Record `TOOL_OUT_OF_SCOPE` rejections via `gateway._record_execution(...)` (or a public `gateway.record_denied(...)` helper).

---

## Finding QA-MCP-003 — Browser Server Wiring Mismatch Between `browser_mcp.py`, `catalogue.json`, and `ToolGateway`
- **Severity:** Medium
- **Affected Component:** `integrations/plugins/catalogue.json`, `integrations/agent/gateway.py`, `integrations/mcp/servers/browser_mcp.py`
- **Reproducible:** Yes (100%)
- **Reproduction:** Inspect `catalogue.json` vs `BUILTIN_TOOL_DEFS["browser_navigate"]` in `gateway.py`.
- **Expected Behavior:** Every native MCP server under `integrations/mcp/servers/` is registered consistently in `catalogue.json` and mapped to its own `plugin_id` in `ToolGateway`.
- **Actual Behavior:** `browser_mcp.py` (`4` tools: `browser_status`, `browser_open_session`, `browser_navigate`, `browser_close_session`) is absent from `catalogue.json`, while `ToolGateway` maps `browser_navigate` to `playwright-browser-official` (which requires `npx`).
- **Evidence:** `MCP_SERVER_INVENTORY.csv`, `MCP_TOOL_INVENTORY.csv`.
- **Impact:** Users without `npx` cannot enable `browser_navigate` through the plugin marketplace even though `browser_mcp.py` exists locally.

---

## Finding QA-MCP-004 — Canonical `registry/studio.db` Has Empty `mcp_capabilities` & Only 3 Legacy Servers
- **Severity:** Low
- **Affected Component:** `registry/studio.db`
- **Reproducible:** Yes (100%)
- **Actual Behavior:** `mcp_servers` contains only `mcp-local-studio`, `mcp-shuttrr`, `mcp-colab`; `mcp_capabilities` has `0` rows; Phase A/B/C native servers are catalogue-only until installed by the user.
- **Impact:** Fresh launch will show 0 cached tools until initial sync/install runs.

---

## Finding QA-MCP-005 — Working-Tree Candidate Drift (`AI Studio 1.7.0-phaseD-fix1.app`)
- **Severity:** Informational
- **Affected Component:** `native/AIStudio/build/`, `KaggleClient.swift`, `candidate/registry/studio.db`
- **Actual Behavior:** An undocumented bundle `AI Studio 1.7.0-phaseD-fix1.app` (`ed6c2ce9...`) exists alongside frozen `AI Studio 1.7.0-phaseD-acceptance.app` (`7e120237...`), and `candidate/registry/studio.db` hash changed (`a76d6bbb...`). Canonical `registry/studio.db` is untouched (`9734a341...`).
