# 05 — Rate-Limit Concurrency & Lifecycle Test Results (`QA-G2-002`)

**Test Suite:** `tests/test_phase_g3_security_remediation.py`
**Command:** `python3 tests/test_phase_g3_security_remediation.py`
**Result:** **PASS** — zero TOCTOU over-admissions across 400 barrier-synchronized calls and cross-instance contention.

## Quantitative Concurrency Results

| Test Case | Configuration | Accepted | Rejected (`RATE_LIMIT_EXCEEDED`) | Handler Invocations | Over-Admissions | Result |
|---|---|---|---|---|---|---|
| `test_qa_g2_002_native_rate_limit_atomic_4x_limit2_100_iters` | 4 threads (`threading.Barrier(4)`), `max_calls_per_min=2`, 100 consecutive iterations (400 total calls) | **200** (2/iter) | **200** (2/iter) | **200** (2/iter) | **0** | **PASS** |
| `test_qa_g2_002_cross_instance_sqlite_contention` | 10 threads (`threading.Barrier(10)`), 10 distinct `ToolGateway` instances sharing 1 SQLite DB, `max_calls_per_min=2` | **2** | **8** | **2** | **0** | **PASS** |

## Lifecycle, Failure & Edge-Case Verification

| Test Case | Scenario | Observed Outcome | Result |
|---|---|---|---|
| `test_qa_g2_002_reservation_lifecycle_error_timeout_cancel` | Handler raises exception -> row finalized to `error` (no stuck `executing`), still counts toward quota | Verified; next call hits `RATE_LIMIT_EXCEEDED` | **PASS** |
| `test_qa_g2_002_reservation_lifecycle_error_timeout_cancel` | Handler exceeds `timeout_s=0.1` -> returns `TOOL_TIMEOUT`, row finalized to `timeout`, counts toward quota | Verified; no stuck `executing` row | **PASS** |
| `test_qa_g2_002_reservation_lifecycle_error_timeout_cancel` | Pre-execution `cancel_event` -> returns `CANCELLED`, does NOT consume quota | Verified; full quota remains available | **PASS** |
| `test_qa_g2_002_reservation_lifecycle_error_timeout_cancel` | In-flight `cancel_event` -> returns `CANCELLED_IN_FLIGHT`, row finalized to `cancelled`/`CANCELLED_IN_FLIGHT`, counts toward quota | Verified | **PASS** |
| `test_qa_g2_002_fail_closed_on_reservation_failure` | Unwritable / corrupted reservation DB path -> returns `AUDIT_WRITE_FAILURE` before handler runs | Verified (`handler_calls == 0`) | **PASS** |
