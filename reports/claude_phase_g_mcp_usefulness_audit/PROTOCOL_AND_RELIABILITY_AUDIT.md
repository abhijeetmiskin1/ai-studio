# Protocol Compliance & Reliability Audit

## 1. JSON-RPC 2.0 & MCP Handshake Compliance
All 10 runnable local stdio servers were probed directly over stdin/stdout:
- **7 Native `studio-*` servers (`_stdio_server.py`):**
  - Startup latency: **23.6 ms – 47.4 ms** (zero external dependencies).
  - Negotiate `2025-11-25` (with fallback to `2025-06-18`, `2024-11-05`).
  - Support `initialize`, `notifications/initialized`, `ping`, `tools/list`, `resources/list`, `prompts/list`, `tools/call`.
  - Return both `content` (JSON text) and `structuredContent` plus accurate `isError` booleans.
- **`mcp-local-studio` (`candidate/studio_mcp.py`) & `local-ai-studio` (`studio_mcp.py`):**
  - Startup latency: **31.1 ms – 32.9 ms**.
  - Support dual-era `2026-07-28` (`server/discover`) and `2025-11-25` / `2025-06-18` / `2024-11-05` (`initialize`), plus `tools`, `resources`, and `prompts`.
  - **Minor Issue:** Both report stale `serverInfo.version = "1.5.35"` instead of `"1.7.0"`, and `tools/call` does not return `structuredContent` (text JSON only).
- **`mcp-shuttrr` (`shutter/mcp_server.py`):**
  - Startup latency: **47.7 ms**.
  - Negotiates `2025-06-18` (valid MCP version negotiation), returns `instructions` in `initialize`, sets accurate `readOnlyHint`/`destructiveHint` annotations, supports JSON-RPC batch arrays, and returns both `content` and `structuredContent`.

## 2. Subprocess & Pipe Reliability
- **Python `MCPHub._stdio_rpc_batch` (`integrations/mcp/hub.py`):** Uses unbuffered binary I/O + `os.read()` + `select.select()` + background stderr drain thread + `start_new_session=True` + `SIGTERM`/`SIGKILL` process-group cleanup. Well-engineered against pipe deadlocks and zombie processes.
  - **Performance Limitation:** `MCPHub` spawns a fresh subprocess for **every** `sync_server` / `call_tool` / `read_resource` / `get_prompt` call (no persistent stdio connection pool). At 25–48 ms per spawn this is acceptable for occasional calls, but stateful servers like `studio-browser` lose all in-memory sessions between `MCPHub` calls!
- **Swift Native `NextGenClient.swift` (`QA-F1-001` Fix Verified):** Phase F.2 replaced sequential stdout-then-stderr reads with `NextGenSubprocessRunner` (concurrent pipe draining + bounded timeout + `SIGTERM`/`SIGKILL` termination). Verified in Phase G via `AIStudio --unit-tests` (`42/42` pass, including 128 KB stderr stress tests `SWIFT-12a..12r`).

## 3. Empirical Edge-Case & Reliability Defects Found
1. **`studio-sqlite` (`sqlite_query_readonly`):** `FORBIDDEN_SQL_RE` uses `\bREPLACE\b`, which falsely rejects legitimate read-only queries using SQLite's built-in scalar `REPLACE(str, from, to)` function (`READONLY_SQL_VIOLATION`).
2. **`studio-sqlite` (`sqlite_describe_table`):** Querying a nonexistent table (`nonexistent_tbl`) returns `{"ok": true, "table": "nonexistent_tbl", "columns": []}` (`isError: false`) instead of `TABLE_NOT_FOUND`.
3. **`studio-browser` Statelessness Under `MCPHub`:** `_MANAGER = BrowserSessionManager()` stores sessions in process memory. Because `MCPHub` spawns a new process per call, any session opened in one `MCPHub.call_tool()` vanishes before the next call.
4. **Stale Regression Runner Binary Reference:** `scripts/run_phase_e_regression.py` still points to `AI Studio 1.7.0-phaseE-mcp-verified.app` instead of `AI Studio 1.7.0-phaseF2-subprocess-hardened.app`.
