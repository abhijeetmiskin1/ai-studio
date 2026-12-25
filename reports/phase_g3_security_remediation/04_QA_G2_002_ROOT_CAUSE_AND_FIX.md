# 04 — QA-G2-002 Root Cause & Atomic Rate-Limiting Fix

**Finding:** `QA-G2-002` (Medium, Security / Reliability)
**Summary:** Replace check-then-record native rate-limiting with atomic SQLite reservation under concurrency and enforce consistent reservation/audit lifecycle.

## Root Cause Analysis

In Phase G.1, `ToolGateway.execute_tool()` performed:
1. Acquire `self._lock` -> `SELECT COUNT(*) FROM agent_tool_executions ...` -> release `self._lock`.
2. Execute the native tool handler (outside the lock).
3. Call `_record_execution()` to `INSERT` the audit row *after* handler completion.

Because no durable reservation row existed during step 2, concurrent threads arriving simultaneously all observed `count < max_calls_per_min` before any thread reached step 3. Under 4 synchronized threads with `max_calls_per_min = 2`, all 4 threads passed admission and executed the handler (a classic TOCTOU race).

A secondary gap existed in `MCPHub.call_tool()`, which pre-inserted an audit row with `status='ok'` rather than `'executing'`, and `check_rate_limit()` did not explicitly include `'executing'` in its counted statuses.

## Implemented Remediation

### 1. Atomic Native Reservation (`integrations/agent/gateway.py::_reserve_native_execution`)
- Executes inside `with self._lock:` using an explicit SQLite `BEGIN IMMEDIATE` transaction (with `busy_timeout=5000` ms) so both in-process threads and cross-instance `ToolGateway` objects sharing the same SQLite database serialize cleanly.
- Inside the single `BEGIN IMMEDIATE` transaction:
  1. Counts rows in `agent_tool_executions` for `(plugin_id, tool_name)` within the 60-second sliding window (`timestamp >= cutoff`) where:
     `status IN ('executing', 'ok', 'error', 'blocked', 'timeout') OR (status = 'cancelled' AND error_code = 'CANCELLED_IN_FLIGHT')`
  2. If `recent >= max_calls_per_min`: rolls back and returns `(False, None)` -> caller records `status='rate_limited'` (`RATE_LIMIT_EXCEEDED`, HTTP 429) without invoking the handler.
  3. If `recent < max_calls_per_min`: immediately inserts a durable `status='executing'` reservation row with `execution_id` and commits before releasing `self._lock`.
- **Fail-Closed Guarantee**: If the reservation write raises a SQLite/I/O error (e.g., read-only DB), `_reserve_native_execution()` raises and `execute_tool()` fails closed with `AUDIT_WRITE_FAILURE` **before** executing the handler.

### 2. In-Place Audit Finalization, Timeout & Cancellation (`integrations/agent/gateway.py`)
- `_record_execution(..., update_existing=True)` updates the reserved `execution_id` row in place to its final state (`ok`, `error`, `timeout`, or `cancelled`) with final `duration_ms`, `error_code`, and `output_preview` (preventing duplicate rows while keeping compatibility with existing monkeypatch tests that call `_record_execution`).
- Added native `timeout_s` enforcement using a single-worker `ThreadPoolExecutor` with `shutdown(wait=False, cancel_futures=True)` on `TimeoutError` so timed-out handlers transition the reservation row to `status='timeout'` (`TOOL_TIMEOUT`) immediately without blocking the caller.
- Pre-execution cancellation (`cancel_event.is_set()` before reservation) returns `CANCELLED` without consuming quota; in-flight cancellation marks `status='cancelled', error_code='CANCELLED_IN_FLIGHT'` so the started execution remains counted in the rate window.

### 3. MCP Hub Alignment (`integrations/mcp/hub.py`)
- Updated `check_rate_limit()` to count `'executing'` alongside `'ok'`, `'error'`, and `'timeout'`.
- Updated `call_tool()` to reserve its `mcp_audit_log` slot with `status='executing'` inside `BEGIN IMMEDIATE` before spawning the subprocess, then finalize to `'ok'`, `'error'`, or `'timeout'` upon completion.
