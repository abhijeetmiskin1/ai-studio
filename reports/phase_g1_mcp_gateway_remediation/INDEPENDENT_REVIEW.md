# Phase G.1 — Independent Diff-Based Review Pass

## Findings Caught & Fixed During Review / Verification
1. **Atomic Approval Rowcount Bug (`integrations/mcp/hub.py`)**: `validate_approval(consume=True)` initially checked `c.rowcount` on `sqlite3.Connection` instead of `cur.rowcount` on the returned `Cursor`. Fixed and verified by replay/mutation/expiry tests.
2. **Silent Crash False-Success (`integrations/mcp/hub.py`)**: When a stdio server answered handshake (`id: 1`) and exited before returning a `tools/call` response (`id: 20`), `resps` was empty and `hub.py` previously fell through with `{}` (`ok=True`). Fixed to fail closed with `status="protocol_error", code="PROTOCOL_ERROR"` and durable audit entry.
3. **N+1 SQLite Discovery Latency (`integrations/agent/gateway.py`)**: Initial `discover_tools()` loop opened 60+ SQLite connections (`31.6 ms` p95), failing `PERF-02 (< 25 ms)`. Refactored to a single batched SQLite read, dropping p95 to **`0.879 ms`**.
4. **`sqlite_describe_table` Parameter & Quoted Identifier Alignment (`gateway.py` + `sqlite_mcp.py`)**: Aligned gateway handler to read `a.get("table")` matching `build_server()`, enabled safe quoted SQLite table names verified against `sqlite_master`, and rejected SQL comments (`--`, `/* */`) in `validate_readonly_sql()`.
5. **Backward Compatibility (`catalogue.json` + `gateway.py`)**: Preserved `studio-web-fetch` at `1.6.0` for Phase B upgrade/rollback test (`B3`) and followed JSON Schema's `additionalProperties` default (`True` unless declared `False`) so Phase C/E secret-redaction tests (`C1`, `AUD-02`) continue passing while strict MCP schemas (`additionalProperties: false`) reject unexpected fields.

## Security & Hygiene Checklist (15/15 Verified)
- Zero `shell=True` subprocesses anywhere in modified files.
- All 9 modified/created Python files pass `py_compile`.
- Zero schema drift between all 7 `studio-*` servers (`build_server()._tools`) and `BUILTIN_TOOL_DEFS` (20/20 tools).
- All 16 regression suites pass (`406/406`, 0 failed) with `DB_PRESERVED: True`.
- Git history, `/Applications`, Keychain, Vantage, prior `.app` bundles, and prior reports untouched.
