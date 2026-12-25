# Prioritized Engineering Remediation Plan (Post-Phase G)

## P0 — Must Fix Before Production Readiness
1. **Fix `ToolGateway.execute_tool()` Dynamic MCP Dispatch Gap (`integrations/agent/gateway.py`):**
   - Route `mcp__<server_id>__<tool_name>` calls discovered from `MCPHub` to `MCPHub.call_tool()` with unified permission checks, `approval_token` binding, and `agent_tool_executions` auditing.
   - Add regression tests proving a synced `MCPHub` server tool can be discovered AND executed (and denied when unapproved) through `ToolGateway`.
2. **Expose All 6 Omitted Native Tools in `ToolGateway` (`integrations/agent/gateway.py`):**
   - Add `sqlite_describe_table`, `extract_links`, `github_list_issues`, `github_list_commits` (and retire or properly wire browser session tools). Derive `BUILTIN_TOOL_DEFS` from a single source of truth shared with `integrations/mcp/servers/*.py` to prevent future drift.
3. **Unify Policy Enforcement Between `ToolGateway` and `MCPHub`:**
   - Stop hardcoding `enabled: True, available: True, permission_level: "allow_once"` for `MCPHub` tools in `ToolGateway.discover_tools()`. Respect `mcp_servers.approved`, `mcp_servers.enabled`, and unified policy decisions, and enforce `max_calls_per_min`.
4. **Execute Live Host GUI + Daemon + External API Acceptance:**
   - Run outside the sandbox on the host macOS desktop with WindowServer, Studio Candidate API (`17802`), Compute Fabric (`17810`), LM Studio (`1234`), Shuttrr (`8484`), `BRAVE_API_KEY`, and outbound internet.

## P1 — High-Impact Cleanup & Defect Fixes
5. **Eliminate Duplicate `integrations/mcp/studio_mcp.py` (`local-ai-studio`):**
   - Consolidate on `integrations/mcp/candidate/studio_mcp.py` (36 tools), bump `SERVER_VERSION` from `1.5.35` to `1.7.0`, add `structuredContent`, and update `catalogue.json` so `local-ai-studio` accurately references the canonical server and its real permission scope.
6. **Retire `studio-browser` Unwired Shim + Remove Redundant Catalogue Entries:**
   - Remove `mcp-fetch-reference` (`reference_unhardened`) and `brave-search-official` from `catalogue.json`.
   - Either wire `studio-browser` to proxy `playwright-browser-official` (with persistent stdio session pooling + SSRF checks) or remove `studio-browser` from `ToolGateway` until wired.
7. **Fix `studio-sqlite` Edge-Case Defects (`integrations/mcp/servers/sqlite_mcp.py`):**
   - Refine `FORBIDDEN_SQL_RE` so benign scalar functions like `REPLACE(col, 'a', 'b')` inside `SELECT` are not falsely rejected (only block write statements like `REPLACE INTO`, `INSERT`, `UPDATE`, `DELETE`, `DROP`, `ALTER`, `CREATE`, `ATTACH`, `DETACH`, `VACUUM`, `REINDEX`, `TRIGGER`), while keeping `mode=ro` + `PRAGMA query_only = ON` as the primary database-engine safety guarantee.
   - Return `ok: False, code: "TABLE_NOT_FOUND"` in `sqlite_describe_table` when `PRAGMA table_info(table)` returns 0 rows.
8. **Update `scripts/run_phase_e_regression.py`:**
   - Point the Swift unit-test entry to `AI Studio 1.7.0-phaseF2-subprocess-hardened.app` and isolate every legacy suite's SQLite path to a temporary DB so running the full runner never mutates `candidate/registry/studio.db`.

## P2 — Product Utility & Security Enhancements
9. **Upgrade `studio-filesystem` & `studio-terminal` Ergonomics:**
   - Add `fs_grep` (ripgrep/regex search) and `fs_read_lines` (`start_line`/`end_line`) to `studio-filesystem`.
   - Expand `studio-terminal` read-only allowlist with `git_diff`, `git_show`, and bounded `rg`.
10. **Evaluate macOS App Sandbox / Developer ID Signing:**
    - Document security posture clearly for users today (ad-hoc signed, app-level security only) and plan Hardened Runtime / notarization for external distribution.
