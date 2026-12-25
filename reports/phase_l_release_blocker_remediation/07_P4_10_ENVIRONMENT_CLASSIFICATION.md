# Phase L — 07 P4-10 Environment Classification

**Finding:** `P4-10` (Regression test `tests/test_mcp_phase4.py` hardcoded `BLOCKED` for `colab-mcp`, failing on unrestricted hosts where `colab-mcp` legitimately syncs)  
**Status:** Remediated and verified (`L-P4-01` PASS; `test_mcp_phase4.py` **12/12 PASS**).

## 1. Root Cause

`tests/test_mcp_phase4.py` (`P4-10`) asserted `colab_ev["classification"] == "BLOCKED"`, encoding an execution-environment accident (sandboxed socket binding blocked) as a product invariant. On an unrestricted host, `colab-mcp` legitimately completes MCP handshake (`2025-11-25`, 1 tool) and honestly awaits browser pairing (`PARTIAL`), causing a false test failure.

## 2. Deterministic Classification Fix

Introduced `classify_colab_environment(...)` in `tests/test_mcp_phase4.py`, which separates environment constraints from product regressions across all 7 states:
- Sandbox socket/launch restriction (`operation not permitted` / `not found`) -> `BLOCKED` (valid environment outcome).
- Unrestricted host sync succeeds (`2025-11-25`, `tools >= 1`) with pairing pending/timeout -> `PARTIAL` (valid live-host outcome).
- Unrestricted host sync + paired execution succeeds -> `VERIFIED` (valid live-host outcome).
- Genuine protocol error, unexpected crash, or missing tool discovery after successful handshake -> `FAILED` (fails the test).

## 3. Secondary WAL-Mode Sandbox Fix

During Phase L 18-suite verification, `test_mcp_phase4.py::db_snapshot()` opened `candidate/registry/studio.db` with `mode=ro` without `immutable=1`, which caused SQLite to fail attempting `-shm` shared-memory initialization on the WAL-mode DB inside the sandbox. Switching `db_snapshot()` to `file:<quoted>?mode=ro&immutable=1` eliminated the sandbox error while keeping `candidate/registry/studio.db` strictly read-only.

## 4. Verification

- `L-P4-01` (`tests/test_phase_l_release_blockers.py`): Deterministically validates all 7 state transitions of `classify_colab_environment` (**PASS**).
- `tests/test_mcp_phase4.py` (within 18-suite isolated runner): **12 passed, 0 failed** (`rc=0`).
