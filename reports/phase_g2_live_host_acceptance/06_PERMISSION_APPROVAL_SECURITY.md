# 06 — Permission, Approval & Security Acceptance

| Check | Status | Notes |
|---|---|---|
| Disabled/unknown server & unknown tool rejected | `PASS (Offline Automated)` | Verified in `test_phase_g1_mcp_gateway.py` (`SERVER_DISABLED`, `UNKNOWN_SERVER`, `UNKNOWN_TOOL`) |
| Malformed MCP identity rejected | `PASS (Offline Automated)` | 7 malformed variants rejected with `INVALID_TOOL_IDENTITY` |
| Invalid arguments rejected | `PASS (Offline Automated)` | Missing required & `additionalProperties: false` extra keys rejected with `INVALID_ARGUMENTS` |
| Token-bound approval (`args_sha256`, TTL, non-replay) | `PARTIAL — DEFECT QA-G2-001` | Works when `approval_id`/`approval_token` are used, **BUT** passing `approved_once=True` without a token bypasses token-bound validation on `mcp__*` tools (`reached_server_without_token: true`) |
| `max_calls_per_min` rate limiting | `PARTIAL — DEFECT QA-G2-002` | Enforced in `MCPHub.call_tool()` (reserves slot under lock), **BUT** native `ToolGateway.execute_tool()` has a TOCTOU burst race (reproduced: 4/4 concurrent calls succeeded with `limit=2`) |
| Audit failure fail-closed | `NOT RUN LIVE — UNSAFE TO INDUCE` | Verified offline in `test_phase_g1_mcp_gateway.py::security_audit_failure_fail_closed` and `AUD-11` |
| Secret redaction | `PASS (Offline Automated)` | Verified zero plaintext leakage in envelopes, `agent_tool_executions`, and `mcp_audit_log` |
