# Phase G.1 — Permission, Token-Bound Approval & Rate-Limit Verification

- **Strictest-Wins Intersection**: `denied` > `allow_once` (`prompt`) > `allow` across `PluginRegistry` and `MCPHub`.
- **Token-Bound Approval Guarantees (`MCPHub.validate_approval`)**:
  - 60-second TTL (`APPROVAL_TTL_SECONDS = 60`).
  - Bound to `server_id`, `tool_name`, and canonical JSON `args_sha256`.
  - Constant-time token comparison via `hmac.compare_digest`.
  - Atomic one-time consumption (`UPDATE mcp_audit_log SET ... WHERE id=? AND status='pending_approval'`, verifying `cur.rowcount == 1`).
- **Durable Sliding-Window Rate Limiting**:
  - Enforced in both `MCPHub.call_tool()` (against `mcp_audit_log`) and `ToolGateway.execute_tool()` (against `agent_tool_executions`) under a `threading.Lock`.
  - Verified with `max_calls_per_min=2`: calls 1 and 2 succeed; call 3 fails closed with `RATE_LIMIT_EXCEEDED` (HTTP 429) and is durably audited.
- **Secret Redaction**: Verified zero plaintext leakage of `api_key` values in returned envelopes, `agent_tool_executions.args_redacted_json`, `agent_tool_executions.result_preview`, and `mcp_audit_log.args_redacted_json`.
