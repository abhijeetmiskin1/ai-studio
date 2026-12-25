# 02 — QA-G2-001 Root Cause & Security Fix

**Finding:** `QA-G2-001` (Medium, Security)
**Summary:** Remove `approved_once=True` bypass for MCP approval-required tools and enforce cryptographic token-bound single-use approval.

## Root Cause Analysis

In Phase G.1, `integrations/agent/gateway.py::_execute_mcp_tool()` implemented token-bound approval validation when `approval_id` and `approval_token` were supplied, but retained a fallback branch:

```python
if eff["approval_required"]:
    if approval_id and approval_token:
        # validate token
    elif not approved_once:
        # mint pending approval and return APPROVAL_REQUIRED
```

Because the `elif not approved_once:` branch fell straight through when a caller passed `approved_once=True` without `approval_id`/`approval_token`, any caller could bypass cryptographic binding (`server_id`, `tool_name`, `args_sha256`, 60-second TTL, and single-use consumption) for approval-required MCP tools.

Additionally, `MCPHub.validate_approval()` relied solely on SQLite's implicit transaction rather than an explicit `BEGIN IMMEDIATE` transaction serialized by an in-process lock, and `cancel_event` in `_execute_mcp_tool()` was evaluated after token consumption rather than before.

## Implemented Remediation

### 1. `integrations/agent/gateway.py` (`_execute_mcp_tool`)
- **Removed `approved_once=True` bypass completely** for MCP approval-required tools.
- Enforced that whenever `eff["approval_required"]` is `True`, **both** `approval_id` and `approval_token` must be non-empty strings.
- If either `approval_id` or `approval_token` is missing (including when `approved_once=True` is passed alone), the gateway mints a pending approval (`MCPHub.create_pending_approval`), records `status="pending_approval"` in `agent_tool_executions`, and returns `APPROVAL_REQUIRED` with **zero** dispatch to `MCPHub.call_tool()`.
- Moved `cancel_event.is_set()` check **before** approval consumption so a pre-cancelled call returns `CANCELLED` without consuming the user's one-time approval token.

### 2. `integrations/mcp/hub.py` (`MCPHub.__init__`, `validate_approval`)
- Added `self._approval_lock = threading.Lock()` to `MCPHub`.
- Wrapped `validate_approval()` in `with self._approval_lock:` and explicit SQLite `BEGIN IMMEDIATE` transaction so concurrent replay attempts against the same `(approval_id, approval_token)` serialize deterministically.
- Preserved full cryptographic binding:
  - Constant-time token comparison (`hmac.compare_digest`).
  - Exact `server_id`, `tool_name`, and canonical JSON `args_sha256` match (`APPROVAL_TARGET_MISMATCH`, `APPROVAL_ARGS_MISMATCH`).
  - 60-second TTL enforcement (`APPROVAL_EXPIRED`).
  - Atomic single-use transition (`UPDATE mcp_audit_log SET status='approved_consumed' WHERE approval_id=? AND status='pending_approval'`, verifying `cur.rowcount == 1`; subsequent attempts fail with `APPROVAL_REPLAYED`).

## Preserved Legitimate Behavior

- **Native built-in tools** (`BUILTIN_TOOL_DEFS`) with `allow_once` continue to honor `approved_once=True` for backward compatibility.
- **No-approval MCP tools** (effective permission `allow` / `allow_persistent`) continue to execute directly without requiring an approval token.
