#!/usr/bin/env python3
"""Phase B — Strictly Jailed Local Workspace Filesystem MCP Server (`studio-filesystem`).

Security guarantees:
- All paths are validated through `validate_jailed_path()` against explicitly approved roots.
- Symlink escapes, `..` traversal, and sensitive credential/dotfile segments are blocked.
- Read-only by default with bounded file sizes.
"""
from __future__ import annotations

import fnmatch
import os
import sys
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import validate_jailed_path, wrap_untrusted_content

MAX_READ_BYTES = 256 * 1024


def _allowed_roots(override_roots: list[str] | None = None) -> list[str]:
    if override_roots:
        return [r for r in override_roots if r]
    raw = os.environ.get("STUDIO_FS_ALLOWED_ROOTS") or ""
    roots = [x.strip() for x in raw.split(os.pathsep) if x.strip()]
    return roots or [str(STUDIO_ROOT)]


def fs_list_dir(path: str, allowed_roots: list[str] | None = None, limit: int = 100) -> dict[str, Any]:
    check = validate_jailed_path(path, _allowed_roots(allowed_roots))
    if not check["ok"]:
        return check
    target = Path(check["resolved_path"])
    if not target.is_dir():
        return {"ok": False, "code": "NOT_A_DIRECTORY", "error": f"Path is not a directory: {path}"}
    entries = []
    for child in sorted(target.iterdir(), key=lambda p: (not p.is_dir(), p.name.lower()))[: max(1, min(limit, 200))]:
        entries.append({
            "name": child.name,
            "type": "directory" if child.is_dir() else "file",
            "size_bytes": child.stat().st_size if child.is_file() else 0,
        })
    return {"ok": True, "path": str(target), "count": len(entries), "entries": entries}


def fs_read_file(path: str, allowed_roots: list[str] | None = None, max_chars: int = 12000) -> dict[str, Any]:
    check = validate_jailed_path(path, _allowed_roots(allowed_roots))
    if not check["ok"]:
        return check
    target = Path(check["resolved_path"])
    if not target.is_file():
        return {"ok": False, "code": "NOT_A_FILE", "error": f"File not found: {path}"}
    raw = target.read_bytes()[:MAX_READ_BYTES]
    text = raw.decode("utf-8", errors="replace")
    wrapped = wrap_untrusted_content(text, source=str(target), content_type="local_file", max_chars=max_chars)
    return {
        "ok": True,
        "path": str(target),
        "size_bytes": target.stat().st_size,
        "content": wrapped["content"],
        "truncated": wrapped["truncated"],
    }


def fs_search_files(root: str, pattern: str = "*", allowed_roots: list[str] | None = None, limit: int = 50) -> dict[str, Any]:
    check = validate_jailed_path(root, _allowed_roots(allowed_roots))
    if not check["ok"]:
        return check
    base = Path(check["resolved_path"])
    if not base.is_dir():
        return {"ok": False, "code": "NOT_A_DIRECTORY", "error": f"Search root is not a directory: {root}"}
    matches = []
    cap = max(1, min(int(limit or 50), 100))
    for dirpath, dirnames, filenames in os.walk(base, followlinks=False):
        dirnames[:] = [d for d in dirnames if not d.startswith(".") and d not in ("node_modules", "__pycache__", ".build")]
        for fn in filenames:
            if fnmatch.fnmatch(fn, pattern or "*"):
                rel = os.path.relpath(os.path.join(dirpath, fn), base)
                matches.append(rel)
                if len(matches) >= cap:
                    return {"ok": True, "root": str(base), "pattern": pattern, "count": len(matches), "matches": matches, "truncated": True}
    return {"ok": True, "root": str(base), "pattern": pattern, "count": len(matches), "matches": matches, "truncated": False}


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-filesystem", version="1.7.0")
    srv.register_tool(
        "fs_list_dir",
        "List files and subdirectories inside an approved workspace directory.",
        {"type": "object", "properties": {"path": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["path"]},
        lambda a: fs_list_dir(str(a.get("path") or ""), limit=int(a.get("limit") or 100)),
        {"readOnlyHint": True},
    )
    srv.register_tool(
        "fs_read_file",
        "Read a text file inside an approved workspace directory (symlink-escape protected).",
        {"type": "object", "properties": {"path": {"type": "string"}, "max_chars": {"type": "integer"}}, "required": ["path"]},
        lambda a: fs_read_file(str(a.get("path") or ""), max_chars=int(a.get("max_chars") or 12000)),
        {"readOnlyHint": True},
    )
    srv.register_tool(
        "fs_search_files",
        "Search filenames matching a glob pattern inside an approved workspace directory.",
        {"type": "object", "properties": {"root": {"type": "string"}, "pattern": {"type": "string"}, "limit": {"type": "integer"}}, "required": ["root"]},
        lambda a: fs_search_files(str(a.get("root") or ""), str(a.get("pattern") or "*"), limit=int(a.get("limit") or 50)),
        {"readOnlyHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()
