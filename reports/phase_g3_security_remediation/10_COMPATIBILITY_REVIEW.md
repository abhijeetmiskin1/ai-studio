# 10 — Backward Compatibility & Non-Regression Review

| Caller / Workflow | Compatibility Impact | Verification |
|---|---|---|
| **Native built-in tools (`allow_once`)** | Legacy `approved_once=True` remains supported for built-in tools in `BUILTIN_TOOL_DEFS`. | `test_qa_g2_001_pre_cancel_preserves_token_and_compat` + `test_abc_plugin_agent_ecosystem.py` (19/19) |
| **No-approval MCP tools (`allow` / `allow_persistent`)** | Execute directly without requiring an approval token. | `test_qa_g2_001_pre_cancel_preserves_token_and_compat` + `test_phase_g1_mcp_gateway.py` (14/14) |
| **Approval-required MCP tools (`allow_once` / `prompt`)** | Breaking security fix (intentional): callers must now complete the 2-step token-bound flow (`APPROVAL_REQUIRED` -> submit `approval_id` + `approval_token`). | `test_phase_g3_security_remediation.py` (9/9) |
| **Existing `_record_execution` monkeypatch tests** | `_record_execution(..., update_existing=True)` falls back cleanly to `INSERT` when `update_existing=False` or no reservation row exists, keeping all prior audit tests green. | `test_phase_d_security_redteam.py` (10/10), `test_phase_g1_mcp_gateway.py` (14/14) |
| **Phase F.2 macOS `.app` bundle** | Untouched on disk; Python backend fixes load externally at runtime without breaking the existing binary. | Binary SHA-256 unchanged; `AIStudio --unit-tests` 42/42 PASS |
| **SQLite Schema (`studio.db`)** | Zero DDL schema migrations required; uses existing `agent_tool_executions` and `mcp_audit_log` columns (`status='executing'`). | Protected DB SHA-256 unchanged |
