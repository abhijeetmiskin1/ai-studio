# AI Studio 1.7.0 — Phase G.1 Final Engineering Report

## Executive Verdict
- **IMPLEMENTATION STATUS**: `COMPLETE` (all 7 Phase G.1 objectives implemented and verified offline)
- **OFFLINE VERIFICATION**: `PASS` (**16/16 suites**, **406 passed, 0 failed**, `DB_PRESERVED: True`)
- **INDEPENDENT DIFF REVIEW**: `PASS` (5 real defects caught and fixed during verification; 15/15 security/hygiene checks verified)
- **LIVE HOST ACCEPTANCE**: `PENDING` (offline sandbox cannot exercise live GUI, loopback studio API `17802`, or external network/Playwright/Brave/GitHub APIs)
- **RELEASE READINESS**: `NOT APPROVED` (offline verification cannot approve release; requires live host acceptance on unlocked macOS desktop)

## Key Achievements
1. **G1-001 Fixed**: `ToolGateway.execute_tool()` now parses canonical `mcp__<server_id>__<tool_name>` identities and dispatches end-to-end through `MCPHub.call_tool()` with full security, rate-limiting, normalization, and dual-table auditing.
2. **G1-002 Fixed**: All **20 native tools** across all 7 `studio-*` servers are exposed in `ToolGateway` with descriptions and JSON schemas derived directly from `build_server()._tools` (zero drift).
3. **G1-003 Fixed**: Unified strictest-wins permission engine, atomic 60s token-bound approvals (`args_sha256`, non-replay), durable 60s sliding-window `max_calls_per_min` rate limiting, and fail-closed durable audit logging. Discovery p95 improved 36x to `0.879 ms`.
4. **G1-004 Fixed**: `studio-browser` honestly marked `engine_wired: false` (`browser_navigate` `execution_capable: false`), pointing live navigation to optional `playwright-browser-official`.
5. **SQLite Hardened**: 3-layer defense (tokenizer + `mode=ro`/`query_only=ON` + C-level `set_authorizer()`), permitting `SELECT REPLACE(...)` while blocking `REPLACE INTO`, comments, multi-statement, DDL/DML, `PRAGMA`, and `ATTACH`/`DETACH`; `sqlite_describe_table` returns `TABLE_NOT_FOUND` for missing tables.
6. **Registry & Catalogue Cleaned**: Reconciled `local-ai-studio` to canonical `integrations/mcp/candidate/studio_mcp.py` (`v1.7.0`, 36 tools, `structuredContent`), non-destructively deprecated legacy `studio_mcp.py`, and blocked accidental install of `mcp-fetch-reference`.
7. **DB-Isolated Regression Runner**: `scripts/run_phase_e_regression.py` isolates all 16 suites to temp DBs, targets Phase F.2 `.app`, and verified `registry/studio.db` + `candidate/registry/studio.db` unchanged.
