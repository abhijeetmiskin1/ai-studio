# AI Studio Part 3 — Automated Regression Results

**Executed:** 2026-12-15 (post-remediation across Python, Compute Scheduler, Math Engine, and Native Swift).

| Test Suite | Command | Passed / Total | Status |
|---|---|---:|---|
| Python Test Suite (`tests/test_*.py` + `compute_scheduler_test.py`) | `python3` runner (19 files, incl. new `test_part3_remediations.py`) | **19 / 19** | **PASS** |
| Deterministic Calculator Suite | `environments/math/bin/python3 tests/calc_cases.py` | **41 / 41** | **PASS** |
| Native Swift Unit Tests | `.build/debug/AIStudio --unit-tests` (incl. new `SWIFT-20` BUG-012) | **53 / 53** | **PASS** |
| Shell Syntax Validation | `bash -n scripts/job-worker` | **1 / 1** | **PASS** |
| SQLite Integrity Check | `PRAGMA integrity_check` on `candidate/registry/studio.db` | **1 / 1** | **PASS** |

## Notable Individual Regression Checks Added in Part 3
- `tests/test_anthropic_compat.py`: `11j` (BUG-008 JSON Schema coercion + retry), `11k` (BUG-009 `optimized_loaded_model_ids`).
- `tests/test_part3_remediations.py`:
  - `test_bug013_atomic_job_next_claim`: 8-process concurrent race on 1 queued job (1 winner, 7 empty) and 3 queued jobs (3 unique winners, 0 duplicates, 5 empty).
  - `test_sqlite_wal_and_synchronous_normal`: Verifies `journal_mode=wal` and `synchronous=1` (`NORMAL`).
  - `test_job_worker_syntax_and_jq_coalesce`: Verifies `bash -n`, executable bit, and BUG-011 `jq` system/developer coalescing.
- `RemediationUnitTests.swift`:
  - `SWIFT-20`: Spawns a strict mock MCP `2026-07-28` stdio server requiring BOTH `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities` on `server/discover` and `tools/list`; verifies `MCPStdioClient` negotiates `2026-07-28` and discovers `ddg_search`.
