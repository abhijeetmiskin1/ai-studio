# 09 — SQLite & Protected Database Integrity

- **Disposable SQLite Read-Only Verification (`PASS`)**:
  - `SELECT REPLACE(txt, 'world', 'qa') AS r FROM items`: `ok=True`
  - `REPLACE INTO items VALUES (2, 'x')`: `BLOCKED`
  - `SELECT 1 -- hi`: `BLOCKED`
  - `SELECT 1; SELECT 2`: `BLOCKED`
  - `PRAGMA table_info(items)`: `BLOCKED`
  - `ATTACH DATABASE ':memory:' AS m`: `BLOCKED`
  - `sqlite_describe_table(..., "my table")`: `ok=True`
  - `sqlite_describe_table(..., "no_such_tbl")`: `code="TABLE_NOT_FOUND"`
- **Protected Database Integrity (Recomputed Post-QA)**:
  - `registry/studio.db`: `9734a3411333a6cffc9038c19bc55c8ec8df7cd1836f9954a086c1330a3b6dca` — **UNCHANGED**
  - `candidate/registry/studio.db`: `58beee44c83471ea24513042fdd40f3bc65ec9fb6ac5fd6ea5ae6c2b2c79524e` — **UNCHANGED**
