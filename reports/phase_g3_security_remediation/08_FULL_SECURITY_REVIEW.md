# 08 — Full Security Review (Adjacent Paths & Threat Model)

Beyond the three discrete Phase G.2 findings, all adjacent gateway, MCP hub, permission, rate-limit, and audit paths were reviewed:

| Security Surface | Check Performed | Outcome |
|---|---|---|
| **MCP Approval Bypass Paths** | Audited `gateway.py` (`execute_tool`, `_execute_mcp_tool`) and `hub.py` (`call_tool`, `validate_approval`, `create_pending_approval`) for any secondary `approved_once` or implicit allow paths | Zero remaining `approved_once` bypasses for MCP tools. |
| **Approval Token Replay & Tampering** | Audited constant-time comparison, `args_sha256` canonicalization (`sort_keys=True`), `server_id`/`tool_name` binding, 60s TTL, `BEGIN IMMEDIATE` + `_approval_lock` serialization | Verified via unit + 8-thread x 10-iteration concurrency stress tests. |
| **Pre-Cancel Token Preservation** | Checked whether a cancelled request could burn a user's valid approval token | Fixed: `cancel_event` is checked before `validate_approval(..., consume=True)`. |
| **Native Rate-Limit TOCTOU** | Audited `execute_tool()` native path and `_reserve_native_execution()` for lock/transaction gaps | Fixed: atomic `BEGIN IMMEDIATE` count + `'executing'` insert inside `self._lock`. |
| **MCP Rate-Limit Reservation** | Audited `MCPHub.call_tool()` and `check_rate_limit()` | Aligned: pre-inserts `status='executing'` inside `BEGIN IMMEDIATE` and counts `'executing'` in sliding window. |
| **Fail-Closed Audit & Reservation** | Tested read-only / unwritable SQLite DB path during reservation | Fails closed with `AUDIT_WRITE_FAILURE`; zero handler executions. |
| **Privilege Escalation Guard** | Re-verified `test_phase_d_security_redteam.py` (10/10) and `test_phase_g1_mcp_gateway.py` (14/14) | All existing SSRF, SQLi/read-only authorizer, secret redaction, and permission-escalation guards intact. |
| **Secret Leakage** | Verified no tokens, API keys, or Keychain items printed in logs, tests, or reports | Clean. |
