# Phase G.1 — SQLite Read-Only Hardening (`studio-sqlite`)

- **File**: `integrations/mcp/servers/sqlite_mcp.py`
- **3-Layer Defense-in-Depth**:
  1. **Tokenizer Validation (`validate_readonly_sql`)**: Permits single `SELECT` / `WITH` queries and benign scalar `REPLACE(...)` ONLY when immediately followed by `(`. Rejects `REPLACE INTO`, SQL comments (`--`, `/* */`), multi-statement `;`, DDL/DML (`INSERT`, `UPDATE`, `DELETE`, `DROP`, `CREATE`, `ALTER`, `VACUUM`), `PRAGMA`, `ATTACH`/`DETACH`, and dangerous functions (`load_extension`, `writefile`, `readfile`, `fts3_tokenizer`, `edit`).
  2. **Read-Only Connection**: Opens via URI `file:<encoded>?mode=ro` + `PRAGMA query_only = ON` inside `validate_jailed_path()` roots.
  3. **SQLite C-Level Authorizer (`conn.set_authorizer(_readonly_authorizer)`)**: Permits only `SQLITE_SELECT`, `SQLITE_READ`, `SQLITE_RECURSIVE`, and non-forbidden `SQLITE_FUNCTION`; denies everything else at the SQLite C engine boundary.
- **Table Schema Inspection (`sqlite_describe_table`)**:
  - Verifies table/view existence via parameterized `SELECT type FROM sqlite_master WHERE type IN ('table', 'view') AND name = ?`.
  - Returns `ok: False, code: "TABLE_NOT_FOUND"` for nonexistent tables.
  - Supports valid SQLite quoted identifiers (e.g., `"quoted table"`) with safe double-quote escaping.
