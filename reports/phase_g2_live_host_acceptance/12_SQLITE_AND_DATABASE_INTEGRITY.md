# Phase G.2 — 12 SQLite and Database Integrity

Live adversarial verification 2026-12-11 against a **disposable temp DB only**.
Protected DBs were never opened writable; hashes re-verified in §24.

## Three-layer defence — LIVE PROVEN

Handler under test: `integrations/mcp/servers/sqlite_mcp.py`
(layer 1 tokenizer `validate_readonly_sql`, layer 2 `mode=ro` + `PRAGMA query_only`,
layer 3 C authorizer on query path).

### Allowed (benign, executed)

| SQL | Result |
|---|---|
| `SELECT REPLACE('abc','b','Z') AS r` | ok — scalar REPLACE permitted |
| `WITH cte AS (SELECT REPLACE(name,'alpha','beta') …) SELECT *` | ok |
| `SELECT * FROM "quoted table"` | ok |
| `SELECT … WHERE note LIKE '%safe;semicolon%'` | ok — semicolon inside string literal not mistaken for multi-statement |

### Blocked (all `READONLY_SQL_VIOLATION`, sample DB byte-identical afterwards)

`REPLACE INTO`, `INSERT`, `UPDATE`, `DELETE`, `DROP TABLE`, `CREATE TABLE`,
`ALTER TABLE`, `PRAGMA table_info`, `PRAGMA query_only=OFF`, `ATTACH`, `DETACH`,
`VACUUM`, `REINDEX`, `SELECT 1; SELECT 2`, trailing `--` comment, `/* block */`
comment, CTE-wrapped INSERT, `load_extension(`, `SELECT …; DROP TABLE …`.
**19/19 blocked.** Post-attack SHA-256 of the sample DB identical (no partial writes).

### Describe-table

| Case | Result |
|---|---|
| `"quoted table"` (space in name) | ok, 2 columns |
| Missing table | `TABLE_NOT_FOUND` |
| Empty name | `INVALID_TABLE_NAME` |

## Protected databases

- `registry/studio.db` and `candidate/registry/studio.db` were only ever read
  (`mode=ro` pragmas / file-hash reads). No probe in this audit targeted them.
- File hashes at audit start matched expected exactly; final comparison in §24/§01.

## Verdict

SQLite three-layer read-only defence: **PASS** (live adversarial matrix, 100% block
rate on attacks, 100% allow rate on benign, zero mutation).
