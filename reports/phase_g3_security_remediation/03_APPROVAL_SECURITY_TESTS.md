# 03 — Approval Security Test Evidence (`QA-G2-001`)

**Test Suite:** `tests/test_phase_g3_security_remediation.py`
**Command:** `python3 tests/test_phase_g3_security_remediation.py`
**Result:** All `QA-G2-001` tests passed (0 failures, 0 server dispatches on rejected calls).

## Test Case Coverage & Observed Results

| Test Case | Scenario Verified | Expected Outcome | Observed Result |
|---|---|---|---|
| `test_qa_g2_001_mcp_approved_once_bypass_blocked` | Call approval-required MCP tool with `approved_once=True` alone, with `approval_id` only, and with `approval_token` only | `APPROVAL_REQUIRED`, pending token issued, `server_calls == 0`, audit `pending_approval` | **PASS** (`server_calls == 0`) |
| `test_qa_g2_001_token_binding_validation_and_single_use` | Wrong token (`APPROVAL_TOKEN_INVALID`), wrong tool (`APPROVAL_TARGET_MISMATCH`), tampered args (`APPROVAL_ARGS_MISMATCH`), expired token (`APPROVAL_EXPIRED`), valid token succeeds once, replay fails (`APPROVAL_REPLAYED`) | All invalid cases blocked with `server_calls == 0`; valid token executes once; replay blocked | **PASS** |
| `test_qa_g2_001_concurrent_replay_single_use` | 10 iterations x 8 threads synchronized with `threading.Barrier(8)` submitting the exact same valid `(approval_id, approval_token)` | Exactly 1 success and 7 `APPROVAL_REPLAYED` per iteration (10/80 successes total) | **PASS** (`10/10` single-use winners, `70/80` rejected) |
| `test_qa_g2_001_pre_cancel_preserves_token_and_compat` | Pre-set `cancel_event` with valid token returns `CANCELLED` without consuming token; subsequent non-cancelled call with same token succeeds; native `allow_once` with `approved_once=True` still works; `allow_persistent` MCP tool runs without token | Token preserved across pre-cancel; native & `allow_persistent` compatibility intact | **PASS** |

## Audit Trail Verification

- Rejected `approved_once=True` calls record `status='pending_approval'` and `error_code='APPROVAL_REQUIRED'` in `agent_tool_executions`.
- Rejected tampered/invalid/replayed calls record `status='blocked'` with their specific `error_code` (`APPROVAL_TOKEN_INVALID`, `APPROVAL_ARGS_MISMATCH`, `APPROVAL_TARGET_MISMATCH`, `APPROVAL_EXPIRED`, `APPROVAL_REPLAYED`).
- Zero invocations of `MCPHub.call_tool()` occur on any rejected approval path.
