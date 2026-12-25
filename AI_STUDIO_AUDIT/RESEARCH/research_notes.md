# AI Studio — Web Research Log (Section 7)

Recorded: 2026-12-15

## 1. Model Context Protocol (MCP) Specification (`2025-11-25` & `2026-07-28`)
- **Sources:**
  - https://modelcontextprotocol.io/specification/2025-11-25/server/tools (2025-11-25)
  - https://modelcontextprotocol.info/specification/ (2026-07-28 Latest)
  - https://modelcontextprotocol.info/docs/concepts/tools/
- **Key Findings:**
  - `2026-07-28` is stateless with per-request version/capability metadata, removing protocol-level initialization handshake and adding mandatory `server/discover` capability discovery.
  - Tool names MUST be 1–128 chars (`[A-Za-z0-9_.-]`). `inputSchema` MUST be a valid JSON Schema object (not null), defaulting to 2020-12 without `$schema`; no-parameter tools should use `{"type": "object", "additionalProperties": false}` or `{"type": "object"}`.
  - Servers MUST validate all tool inputs, implement access controls, rate limit invocations, and sanitize tool outputs; clients SHOULD prompt for confirmation on sensitive operations and log tool usage for audit.
- **Validation against AI Studio:**
  - `Phase L` (`L-MCP-01`..`L-MCP-08`) and `L-SEC-01`..`L-SEC-12` align with 2026-07-28 stateless discovery, staged fallback (`2025-11-25`, `2025-06-18`, `2024-11-05`), approval tokens, rate limiting, and audit logging.

## 2. SQLite WAL Mode, Concurrency & Durability
- **Sources:**
  - https://www.sqlite.org/pragma.html (2026-12-04)
  - https://blog.codercops.com/blog/sqlite-wal-mode-explained-production-settings-2026 (2026-10-12)
- **Key Findings:**
  - `PRAGMA journal_mode=WAL` + `PRAGMA synchronous=NORMAL` + `PRAGMA busy_timeout=5000+` is the recommended production pattern for local single-host concurrency.
  - Deferred read transactions that upgrade to write can fail immediately with `SQLITE_BUSY` despite `busy_timeout`; multi-step write transactions should use `BEGIN IMMEDIATE` and stay short.
  - Periodic `PRAGMA wal_checkpoint(TRUNCATE)` prevents unbounded `-wal` growth when readers finish.
- **Validation against AI Studio:**
  - `scripts/gateway.py` and `scripts/studio_api.py` set `PRAGMA busy_timeout=15000`, `PRAGMA journal_mode=WAL`, and `PRAGMA synchronous=NORMAL`.

## 3. JSON Schema Sanitization for `llama.cpp` / LM Studio Tool Calling
- **Observation from Live Mac Test (`BUG-008`):**
  - `llama.cpp` JSON schema grammar parser rejects non-integer, negative, or non-numeric `minLength`/`maxLength`/`minItems`/`maxItems`/`minProperties`/`maxProperties` (e.g., `JSON schema error at #/$defs/FeedbackExample/properties/id: minLength must be a non-negative integer`).
- **Remediation Applied:**
  - `sanitize_json_schema()` in `scripts/gateway.py` now coerces valid non-negative integer constraints and strips invalid values, and `_send_upstream_chat()` retries without `tools` on `"json schema error"`.
