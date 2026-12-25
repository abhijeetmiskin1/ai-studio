#!/usr/bin/env python3
"""Phase B / Phase G.1 — Read-Only SQLite Inspector MCP Server (`studio-sqlite`).

Security guarantees:
- Opens SQLite databases strictly in read-only URI mode (`mode=ro`) + `PRAGMA query_only = ON`.
- Enforces SQLite engine-level `set_authorizer()` allowing ONLY SELECT/READ/RECURSIVE
  and safe scalar/aggregate functions (denying writes, DDL, PRAGMA, ATTACH, DETACH,
  load_extension, and file I/O functions at the C library boundary).
- Tokenizes SQL outside string literals and comments to reject multi-statement queries,
  non-SELECT/WITH queries, and write/DDL statements while safely permitting benign
  scalar functions such as `SELECT REPLACE(col, 'a', 'x')`.
- Validates database file path against approved workspace roots via `validate_jailed_path`.
"""
from __future__ import annotations

import os
import re
import sqlite3
import sys
from pathlib import Path
from typing import Any
from urllib.parse import quote

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import validate_jailed_path

FORBIDDEN_SQL_KEYWORDS = frozenset({
    "INSERT",
    "UPDATE",
    "DELETE",
    "DROP",
    "ALTER",
    "CREATE",
    "ATTACH",
    "DETACH",
    "VACUUM",
    "REINDEX",
    "TRIGGER",
    "EXEC",
    "EXECUTE",
    "PRAGMA",
    "BEGIN",
    "COMMIT",
    "ROLLBACK",
    "SAVEPOINT",
    "RELEASE",
    "LOAD_EXTENSION",
})
FORBIDDEN_SQL_FUNCTIONS = frozenset({
    "load_extension",
    "fts3_tokenizer",
    "writefile",
    "readfile",
    "edit",
})
TABLE_NAME_RE = re.compile(r"^[A-Za-z_][A-Za-z0-9_]{0,127}$")

_SQL_TOKEN_RE = re.compile(
    r"""
    (?P<line_comment>--[^\n]*)
    |(?P<block_comment>/\*[\s\S]*?\*/)
    |(?P<single_quote>'(?:''|[^'])*')
    |(?P<double_quote>"(?:""|[^"])*")
    |(?P<backtick>`(?:``|[^`])*`)
    |(?P<bracket>\[[^\]]*\])
    |(?P<word>[A-Za-z_][A-Za-z0-9_]*)
    |(?P<semi>;)
    |(?P<lparen>\()
    |(?P<other>[^\sA-Za-z0-9_;()'\"`\[\]-]+)
    """,
    re.VERBOSE,
)


def _readonly_authorizer(action: int, arg1: str | None, arg2: str | None, dbname: str | None, source: str | None) -> int:
    """SQLite C-level authorizer permitting strictly read-only SELECT execution."""
    if action in (sqlite3.SQLITE_SELECT, sqlite3.SQLITE_READ):
        return sqlite3.SQLITE_OK
    recursive_action = getattr(sqlite3, "SQLITE_RECURSIVE", None)
    if recursive_action is not None and action == recursive_action:
        return sqlite3.SQLITE_OK
    if action == sqlite3.SQLITE_FUNCTION:
        fn_name = (arg2 or arg1 or "").strip().lower()
        if fn_name in FORBIDDEN_SQL_FUNCTIONS:
            return sqlite3.SQLITE_DENY
        return sqlite3.SQLITE_OK
    return sqlite3.SQLITE_DENY


def validate_readonly_sql(sql: str) -> dict[str, Any]:
    """Validate that `sql` is a single read-only SELECT / WITH query.

    Safely permits benign scalar functions like `REPLACE(x, 'a', 'b')` while
    blocking `REPLACE INTO`, write/DDL statements, PRAGMA writes, ATTACH/DETACH,
    multi-statement queries, and dangerous file/extension functions.
    """
    raw = (sql or "").strip()
    if not raw:
        return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Only SELECT / WITH read-only queries are allowed"}

    # Check for unclosed comments or quotes
    if "/*" in raw and "*/" not in raw:
        return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Malformed SQL comment"}

    tokens: list[tuple[str, str]] = []
    for m in _SQL_TOKEN_RE.finditer(raw):
        kind = m.lastgroup or ""
        val = m.group(0)
        if kind in ("line_comment", "block_comment"):
            return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "SQL comments are forbidden in read-only queries"}
        tokens.append((kind, val))

    # Strip a single trailing semicolon only
    while tokens and tokens[-1][0] == "semi":
        tokens.pop()

    if not tokens:
        return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Only SELECT / WITH read-only queries are allowed"}

    # Reject any remaining semicolon (multi-statement injection)
    if any(kind == "semi" for kind, _ in tokens):
        return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Multi-statement SQL is forbidden"}

    first_kind, first_val = tokens[0]
    if first_kind != "word" or first_val.upper() not in ("SELECT", "WITH"):
        return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Only SELECT / WITH read-only queries are allowed"}

    for idx, (kind, val) in enumerate(tokens):
        if kind != "word":
            continue
        upper = val.upper()
        if upper in FORBIDDEN_SQL_KEYWORDS:
            return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": f"Write, DDL, or administrative SQL keyword '{upper}' is forbidden"}
        if upper == "REPLACE":
            # Permit scalar function REPLACE(...) ONLY when immediately followed by '('
            next_kind = tokens[idx + 1][0] if idx + 1 < len(tokens) else None
            if next_kind != "lparen":
                return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": "Write statement 'REPLACE' is forbidden"}
        if val.lower() in FORBIDDEN_SQL_FUNCTIONS:
            next_kind = tokens[idx + 1][0] if idx + 1 < len(tokens) else None
            if next_kind == "lparen":
                return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": f"SQL function '{val}' is forbidden"}

    cleaned = raw.rstrip().rstrip(";").strip()
    return {"ok": True, "sql": cleaned}


def _open_readonly(
    db_path: str,
    allowed_roots: list[str] | None = None,
    install_authorizer: bool = False,
) -> tuple[sqlite3.Connection | None, dict[str, Any] | None]:
    roots = allowed_roots or [x for x in (os.environ.get("STUDIO_SQLITE_ALLOWED_ROOTS") or "").split(os.pathsep) if x] or [str(STUDIO_ROOT)]
    check = validate_jailed_path(db_path, roots)
    if not check["ok"]:
        return None, check
    resolved = Path(check["resolved_path"])
    if not resolved.is_file():
        return None, {"ok": False, "code": "DB_NOT_FOUND", "error": f"SQLite file not found: {db_path}"}
    uri = f"file:{quote(str(resolved))}?mode=ro"
    conn = sqlite3.connect(uri, uri=True, timeout=5)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA query_only = ON")
    if install_authorizer:
        conn.set_authorizer(_readonly_authorizer)
    return conn, None


def sqlite_list_tables(db_path: str, allowed_roots: list[str] | None = None) -> dict[str, Any]:
    conn, err = _open_readonly(db_path, allowed_roots)
    if err or conn is None:
        return err or {"ok": False, "error": "Unable to open database"}
    try:
        rows = conn.execute(
            "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' ORDER BY name"
        ).fetchall()
        return {"ok": True, "count": len(rows), "tables": [dict(r) for r in rows]}
    finally:
        conn.close()


def sqlite_describe_table(db_path: str, table: str, allowed_roots: list[str] | None = None) -> dict[str, Any]:
    raw_table = (table or "").strip()
    if len(raw_table) >= 2 and (
        (raw_table.startswith('"') and raw_table.endswith('"'))
        or (raw_table.startswith("`") and raw_table.endswith("`"))
        or (raw_table.startswith("[") and raw_table.endswith("]"))
    ):
        raw_table = raw_table[1:-1].strip()
    if not raw_table or len(raw_table) > 128 or any(ord(ch) < 32 for ch in raw_table):
        return {"ok": False, "code": "INVALID_TABLE_NAME", "error": "Invalid SQLite table name"}
    conn, err = _open_readonly(db_path, allowed_roots)
    if err or conn is None:
        return err or {"ok": False, "error": "Unable to open database"}
    try:
        exists = conn.execute(
            "SELECT type FROM sqlite_master WHERE type IN ('table', 'view') AND name = ?",
            (raw_table,),
        ).fetchone()
        if not exists:
            return {
                "ok": False,
                "code": "TABLE_NOT_FOUND",
                "error": f"Table or view '{raw_table}' not found in SQLite database",
                "table": raw_table,
            }
        escaped = raw_table.replace('"', '""')
        cols = conn.execute(f'PRAGMA table_info("{escaped}")').fetchall()
        return {"ok": True, "table": raw_table, "object_type": exists["type"], "columns": [dict(c) for c in cols]}
    finally:
        conn.close()


def sqlite_query_readonly(db_path: str, sql: str, limit: int = 50, allowed_roots: list[str] | None = None) -> dict[str, Any]:
    check = validate_readonly_sql(sql)
    if not check["ok"]:
        return check
    q = check["sql"]
    conn, err = _open_readonly(db_path, allowed_roots, install_authorizer=True)
    if err or conn is None:
        return err or {"ok": False, "error": "Unable to open database"}
    try:
        cap = max(1, min(int(limit or 50), 200))
        cur = conn.execute(q)
        rows = [dict(r) for r in cur.fetchmany(cap)]
        return {"ok": True, "row_count": len(rows), "rows": rows}
    except sqlite3.DatabaseError as exc:
        msg = str(exc)
        if "not authorized" in msg.lower():
            return {"ok": False, "code": "READONLY_SQL_VIOLATION", "error": f"Blocked by SQLite read-only authorizer: {msg}"}
        return {"ok": False, "code": "SQL_ERROR", "error": msg}
    except sqlite3.Error as exc:
        return {"ok": False, "code": "SQL_ERROR", "error": str(exc)}
    finally:
        conn.close()


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-sqlite", version="1.7.0")
    srv.register_tool(
        "sqlite_list_tables",
        "List tables and views in an approved SQLite database (read-only).",
        {"type": "object", "properties": {"db_path": {"type": "string"}}, "required": ["db_path"]},
        lambda a: sqlite_list_tables(str(a.get("db_path") or "")),
        {"readOnlyHint": True},
    )
    srv.register_tool(
        "sqlite_describe_table",
        "Inspect column schema for a table in an approved SQLite database (read-only).",
        {"type": "object", "properties": {"db_path": {"type": "string"}, "table": {"type": "string"}}, "required": ["db_path", "table"]},
        lambda a: sqlite_describe_table(str(a.get("db_path") or ""), str(a.get("table") or "")),
        {"readOnlyHint": True},
    )
    srv.register_tool(
        "sqlite_query_readonly",
        "Execute a bounded read-only SELECT query on an approved SQLite database.",
        {"type": "object", "properties": {"db_path": {"type": "string"}, "sql": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["db_path", "sql"]},
        lambda a: sqlite_query_readonly(str(a.get("db_path") or ""), str(a.get("sql") or ""), int(a.get("limit") or 50)),
        {"readOnlyHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()
