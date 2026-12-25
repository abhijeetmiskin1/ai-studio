# Phase G.1 — Unified Gateway Dispatch Implementation

- **Modified Files**:
  - `integrations/agent/gateway.py`: Added `parse_mcp_tool_id`, `format_mcp_tool_id`, `_extract_server_schemas`, `_normalize_mcp_result`, `evaluate_effective_permission`, `_execute_mcp_tool`, and upgraded `discover_tools` + `execute_tool`.
  - `integrations/mcp/hub.py`: Added `PersistentStdioSession`, `get_policy_rule`, `check_rate_limit`, `create_pending_approval`, `validate_approval`, `get_persistent_session`, `close_persistent_sessions`; bumped `clientInfo.version` to `1.7.0`; fixed `cur.rowcount` atomic approval consumption and fail-closed `PROTOCOL_ERROR` on empty crash responses.
  - `integrations/agent/runtime.py`: Added `sqlite_describe_table`, `extract_links`, `github_list_issues`, and `github_list_commits` to intent routing.
- **Verified Dispatch Outcomes (`tests/test_phase_g1_mcp_gateway.py`)**:
  - Real stdio `MCPHub` server (`mcp__test-echo__echo`): `ok=True`, `audit_recorded=True`, `mcp_audit_id` linked.
  - Real `mcp-local-studio` (`mcp__mcp-local-studio__list_capabilities`): dispatched end-to-end through real `candidate/studio_mcp.py` stdio subprocess (never `UNKNOWN_TOOL`; returns honest offline API error in sandbox).
  - Error codes verified: `INVALID_TOOL_IDENTITY`, `UNKNOWN_SERVER`, `SERVER_DISABLED`, `UNKNOWN_TOOL`, `INVALID_ARGUMENTS`, `PERMISSION_DENIED`, `APPROVAL_REQUIRED`, `APPROVAL_MISMATCH`, `APPROVAL_TOKEN_MISMATCH`, `APPROVAL_REPLAY_OR_INVALID`, `APPROVAL_EXPIRED`, `RATE_LIMIT_EXCEEDED`, `TIMEOUT`, `PROTOCOL_ERROR`, `CANCELLED`, `AUDIT_WRITE_FAILURE`.
  - Concurrency & Stateful Persistence: 4-worker parallel `ThreadPoolExecutor` dispatch passed with zero races; `PersistentStdioSession` preserved state across calls (`counter: 1 -> 2`) and recovered automatically after intentional child crash (`counter: 1`).
