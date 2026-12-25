# 12 — Independent Code & Evidence Review

## Verification of Phase G.1's 5 Reported Fixes
1. **Atomic `cur.rowcount` (`integrations/mcp/hub.py`)**: CONFIRMED present (`cur = c.execute(...); if cur.rowcount != 1:`).
2. **Crash empty-response `PROTOCOL_ERROR` (`integrations/mcp/hub.py`)**: CONFIRMED present (`if not resps: ... code="PROTOCOL_ERROR"`).
3. **Batched `discover_tools()` (`integrations/agent/gateway.py`)**: CONFIRMED present (single SQLite connection reading `studio_plugins`, `studio_plugin_permissions`, `mcp_policies`, `mcp_servers`, `mcp_capabilities`).
4. **SQLite comments & quoted identifiers (`integrations/mcp/servers/sqlite_mcp.py`)**: CONFIRMED present and independently reproduced.
5. **Backward-compatible `additionalProperties` & `B3` baseline (`gateway.py`, `catalogue.json`)**: CONFIRMED present.

## Independent Adversarial Findings (Not Modified)
- **`QA-G2-001` (MEDIUM)**: `integrations/agent/gateway.py::_execute_mcp_tool()` allows `approved_once=True` without `approval_id`/`approval_token`, bypassing cryptographic token-bound approval (`args_sha256`, 60s TTL, non-replay) on `mcp__*` tools.
- **`QA-G2-002` (MEDIUM)**: `integrations/agent/gateway.py::execute_tool()` native rate-limit check (`_check_native_rate_limit`) releases `self._lock` before writing to `agent_tool_executions`, enabling concurrent burst bypasses (4/4 succeeded under `limit=2`).
- **`QA-G2-003` (LOW)**: Phase F.2 `.app` `Info.plist` still has `CFBundleShortVersionString = "1.5.35"` instead of `"1.7.0"`.
