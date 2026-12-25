# Phase G.1 — Unified Durable Audit Trail

- **Dual-Table Correlation**:
  - Every `ToolGateway.execute_tool()` call (native or `mcp__*`) records an immutable row in `agent_tool_executions` with `execution_id`, `request_id`, `plugin_id`, `server_id`, `tool_name`, `permission_category`, `policy_decision`, `status`, `duration_ms`, `args_redacted_json`, `result_preview`, `provenance_json`, `error_code`, and `error_message`.
  - Every `MCPHub.call_tool()` execution additionally records in `mcp_audit_log` and returns `mcp_audit_id` in the `ToolGateway` envelope for cross-table traceability.
- **Fail-Closed Audit Behavior**:
  - Denied calls preserve their original denial code (e.g., `PERMISSION_DENIED`) while surfacing `audit_recorded: False` and `audit_error` if SQLite is unwritable (preserving Phase E `AUD-11` contract).
  - Successful executions (`ok=True`) fail closed with `ok=False, code="AUDIT_WRITE_FAILURE", audit_recorded=False` when durable audit persistence fails (`fail_closed_on_audit_error=True`).
