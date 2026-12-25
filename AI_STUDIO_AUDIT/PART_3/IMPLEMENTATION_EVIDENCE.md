# AI Studio Part 3 — Implementation Evidence & Modified Files

## Modified Source Files
1. `scripts/gateway.py` (hardlinked with `candidate/scripts/gateway.py`): BUG-008 JSON Schema sanitization + retry, BUG-009 `opt_info` NameError fix.
2. `scripts/job-worker` (hardlinked with `candidate/scripts/job-worker`, mode `0755`): BUG-010 schema sanitization before LM Studio `:1234`, BUG-011 `jq` system coalescing + `.tmp` cleanup, BUG-013 `job-next --claim` + `CLAIMING` crash recovery, PWR-001 adaptive idle backoff (`0.2s -> 1.5s`).
3. `scripts/studio_db.py` (hardlinked with `candidate/scripts/studio_db.py`): BUG-013 atomic `BEGIN IMMEDIATE` `job-next --claim`, PERF-001 `PRAGMA synchronous=NORMAL`.
4. `native/AIStudio/Sources/AIStudio/Core/MCPToolBridge.swift`: BUG-012 `protocol2026Meta()` with `io.modelcontextprotocol/clientCapabilities` injected on `server/discover` and all `2026-07-28` requests.
5. `native/AIStudio/Sources/AIStudio/App/ContentView.swift`: UX-001 sidebar `Help` button hit target, active pill highlight, focus sync, and `⌘?` shortcut.
6. `tests/test_anthropic_compat.py`: Added regression tests `11j` (BUG-008) and `11k` (BUG-009).
7. `tests/test_part3_remediations.py`: New regression test file covering BUG-013 (8-process race), SQLite WAL + `synchronous=NORMAL`, and BUG-011 `jq` coalescing.
8. `native/AIStudio/Sources/AIStudio/Core/RemediationUnitTests.swift`: Added `SWIFT-20` verifying BUG-012 MCP `2026-07-28` `_meta` envelope on `server/discover` and `tools/list`.

## Database Changes Applied
- `candidate/registry/studio.db`: Added 4 composite indexes (`idx_jobs_state_created`, `idx_request_logs_endpoint`, `idx_leases_state_expires`, `idx_usage_model_started`) + `ANALYZE`; `PRAGMA integrity_check = ok`.

## Build Artifact Produced
- `native/AIStudio/build/AI Studio 1.7.0-part3-rc.app` (arm64 release binary, ad-hoc signed `com.abhijeet.aistudio.native`; frozen `AI Studio 1.7.0.app` preserved untouched).
