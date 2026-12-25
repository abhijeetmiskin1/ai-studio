# Phase M — 11 Database and Data Integrity

**Evidence:** `raw/01_baseline_and_runtime.txt`, `raw/03_db_perf_and_disk_inventory.txt`, `raw/12_final_regression_18_suites.txt`

## 1. Read-Only Immutable Database Inspection

| Database Path | `user_version` | `PRAGMA quick_check` | Tables | Non-Empty Tables Summary | Byte SHA-256 | Integrity Status |
|---|---:|---|---:|---|---|---|
| `registry/studio.db` | `16` | `ok` | `40` | `api_clients: 8`, `jobs: 336`, `request_logs: 834`, `events: 1242`, `usage_events: 193`, `model_leases: 96`, `gw_output: 51`, `mcp_servers: 3`, `documents: 1`, `chunks: 6`, `training_runs: 3`, `experiments: 1` | `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` | **100% BYTE-IDENTICAL TO PHASE K & L** |
| `candidate/registry/studio.db` | `0` | `ok` | `0` | `{}` (empty initialized file) | `89a2318c76452be80e1d743f163f3dd96623b2b05604aa06985c6b5501238362` | **LOGICAL IDENTITY PRESERVED (`DB_PRESERVED: True`)**; byte digest changed externally from Phase L (`547151b1...`) due to WAL checkpointing by live PID `91160` |

## 2. Isolation Proof Across All 18 Regression Suites

`scripts/run_phase_e_regression.py` redirects every child suite to a fresh temporary SQLite file via `STUDIO_REGISTRY_DB` and `AI_STUDIO_DB`, checks both byte hashes and `mode=ro&immutable=1` logical snapshots before and after every suite, and confirmed `DB_PRESERVED: True` across all 18 suites (450/450 tests).
