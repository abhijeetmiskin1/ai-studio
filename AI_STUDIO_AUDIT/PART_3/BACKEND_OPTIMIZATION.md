# AI Studio Part 3 — Backend, Database, Performance & Power Optimization

## 1. Concurrency & Queue Safety (`scripts/studio_db.py`, `scripts/job-worker`)
- **Atomic Job Claiming (BUG-013):** Added `--claim` flag to `studio_db.py job-next`, wrapping candidate selection and state transition (`QUEUED|WAITING_FOR_MEMORY|WAITING_FOR_LEASE -> CLAIMING`) in a `BEGIN IMMEDIATE` / `COMMIT` transaction. Eliminates duplicate job execution under concurrent workers (verified with 8-process race tests, 0 duplicates).
- **Crash Recovery:** Added `CLAIMING` to `job-worker::recover_stale()` so interrupted claims are cleanly reconciled on worker restart.
- **Lock-Aware Dispatch:** `job-worker` now checks `lock_state` before claiming a job, preventing premature state transitions when the heavy workload lock is held.

## 2. SQLite Storage & Indexing (`candidate/registry/studio.db`, `scripts/studio_db.py`)
- **WAL + `PRAGMA synchronous=NORMAL`:** Enabled `synchronous=NORMAL` in `studio_db.py::conn()` alongside `journal_mode=WAL` and `busy_timeout=15000`, reducing per-commit fsync overhead while maintaining full crash durability in WAL mode.
- **Compaction & Pruning:** Reduced `candidate/registry/studio.db` from `26.34 MB` to `4.81 MB` (`-81.7%`) and pruned stale `request_logs` (`-98.0%` vs initial 57,689 rows), improving `GROUP BY endpoint` p50 by `73.9x` (`7.615 ms -> 0.103 ms`).
- **Composite Indexes + `ANALYZE`:** Added 4 covering/composite indexes (`idx_jobs_state_created`, `idx_request_logs_endpoint`, `idx_leases_state_expires`, `idx_usage_model_started`), eliminating temporary B-tree sorts on `request_logs` (`3.30x` faster, `0.3068 ms -> 0.0931 ms`), `model_leases` (`2.00x` faster, `0.0056 ms -> 0.0028 ms`), and `usage_events` (`1.30x` faster, `0.0187 ms -> 0.0144 ms`).

## 3. CPU & Power Efficiency (`scripts/job-worker`)
- **Adaptive Idle Backoff:** Replaced fixed `SLEEP=0.2` polling with exponential backoff (`0.2s -> 0.4s -> 0.8s -> 1.5s`, configurable via `AI_STUDIO_IDLE_MAX_SLEEP`) that immediately resets to `0.2s` whenever work arrives.
- **Measured Impact:** Cuts steady-state idle Python subprocess spawns across main + control worker lanes by **`85.3%`** (`~545/min -> 80/min`) and reduces 4s burst-to-idle spawns by **`75.6%`** (`19 -> 5`), with zero regression to active-job dispatch latency (`0.20s`).

## 4. Gateway & Worker Protocol Reliability (`scripts/gateway.py`, `scripts/job-worker`, `MCPToolBridge.swift`)
- **JSON Schema Sanitization (BUG-008 & BUG-010):** Both the managed gateway (`:17817`) and direct `job-worker` chat path now sanitize `$defs`/`$ref` and non-negative integer constraints before calling LM Studio (`:1234`), with automatic tool-strip retry in the gateway.
- **MCP `2026-07-28` Stateless Envelope (BUG-012):** `MCPStdioClient` now attaches both `io.modelcontextprotocol/protocolVersion` and `io.modelcontextprotocol/clientCapabilities` (plus `clientInfo`) inside `params._meta` on `server/discover` and all subsequent `2026-07-28` requests (`tools/list`, `resources/list`, `prompts/list`, `tools/call`).
