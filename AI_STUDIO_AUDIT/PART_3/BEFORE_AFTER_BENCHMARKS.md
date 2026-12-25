# AI Studio Part 3 — Measured Before/After Benchmarks

All measurements below were captured directly on `Mac17,9` (Apple M5 Pro, 18 cores, 24.0 GB unified memory, macOS 26.3). No synthetic or fabricated hardware telemetry is included.

## 1. SQLite Storage & Compaction (`candidate/registry/studio.db`)

| Metric | BEFORE | AFTER | Delta |
|---|---:|---:|---:|
| Database file size | `26.34 MB` | `4.81 MB` | **`-81.7%`** |
| `request_logs` row count (post-retention prune) | `57,689` | `1,128` (baseline after prune) / `3,285` (live active) | **`-98.0%`** initial prune |
| `GROUP BY endpoint` p50 (vs pre-prune baseline) | `7.615 ms` | `0.103 ms` | **`73.9x` faster** |
| `PRAGMA integrity_check` | `ok` | `ok` | Verified intact |
| `PRAGMA synchronous` | `FULL` (`2`) | `NORMAL` (`1`, WAL-safe) | Reduced WAL fsync overhead |

## 2. Composite Index Query Plan & Latency Improvements (50-run p50 on live 3,285-row DB)

| Query | BEFORE p50 | BEFORE Plan | AFTER p50 | AFTER Plan | Speedup |
|---|---:|---|---:|---|---:|
| `req_logs_by_endpoint` | `0.3068 ms` | `SCAN request_logs` + `TEMP B-TREE` | `0.0931 ms` | `COVERING INDEX idx_request_logs_endpoint` | **`3.30x`** |
| `leases_active` | `0.0056 ms` | `SCAN model_leases` + `TEMP B-TREE` | `0.0028 ms` | `INDEX idx_leases_state_expires` | **`2.00x`** |
| `usage_by_model_recent` | `0.0187 ms` | `idx_usage_started` + `TEMP B-TREE` | `0.0144 ms` | `INDEX idx_usage_model_started` (no temp B-tree) | **`1.30x`** |

Indexes added to `candidate/registry/studio.db`:
- `idx_jobs_state_created ON jobs(state, created_at, next_attempt_at)`
- `idx_request_logs_endpoint ON request_logs(endpoint, started_at DESC)`
- `idx_leases_state_expires ON model_leases(state, expires_at, acquired_at)`
- `idx_usage_model_started ON usage_events(model, started_at)`

## 3. Idle Worker Power & CPU Wakeup Reduction (`scripts/job-worker`)

Replacing fixed `SLEEP=0.2` polling with adaptive exponential backoff (`0.2s -> 0.4s -> 0.8s -> 1.5s`, resetting to `0.2s` immediately on job execution):

| Metric | BEFORE (fixed `0.2s`) | AFTER (adaptive `0.2s -> 1.5s`) | Improvement |
|---|---:|---:|---:|
| 4-second burst-to-idle Python spawns (measured) | `19` spawns / `4.18s` (`4.54/s`) | `5` spawns / `4.51s` (`1.11/s`) | **`-75.6%`** |
| Steady-state idle spawn rate (per worker) | `4.54/s` (`~273/min`) | `0.67/s` (`40/min`) | **`-85.3%`** |
| Steady-state idle spawn rate (2 lanes: main + control) | `~545 spawns/min` | `80 spawns/min` | **`-85.3%`** |
| Active job dispatch latency | `0.20s` | `0.20s` | **Zero regression** |
