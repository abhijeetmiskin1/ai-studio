#!/usr/bin/env python3
"""Phase B — Controlled Read-Only Developer Terminal MCP Server (`studio-terminal`).

Security guarantees:
- Strict allowlist of read-only inspection commands (no shell interpolation, never shell=True).
- Jailed working directory validated against approved roots.
- Any write, destructive, network, or unallowlisted command is immediately rejected.
"""
from __future__ import annotations

import os
import subprocess
import sys
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import redact_text, validate_jailed_path

READONLY_ALLOWLIST: dict[str, list[str]] = {
    "git_status": ["git", "status", "--short"],
    "git_branch": ["git", "branch", "--show-current"],
    "git_log_recent": ["git", "log", "-n", "10", "--oneline"],
    "python_version": [sys.executable, "--version"],
    "list_dir": ["ls", "-la"],
}


def run_readonly_command(command_key: str, cwd: str | None = None, allowed_roots: list[str] | None = None) -> dict[str, Any]:
    if command_key not in READONLY_ALLOWLIST:
        return {
            "ok": False,
            "code": "COMMAND_NOT_ALLOWLISTED",
            "error": f"Command '{command_key}' is not in the read-only allowlist ({', '.join(sorted(READONLY_ALLOWLIST))}). Write/exec commands require explicit confirmation.",
        }
    roots = allowed_roots or [x for x in (os.environ.get("STUDIO_TERMINAL_ROOTS") or "").split(os.pathsep) if x] or [str(STUDIO_ROOT)]
    target_cwd = cwd or roots[0]
    check = validate_jailed_path(target_cwd, roots)
    if not check["ok"]:
        return check

    argv = READONLY_ALLOWLIST[command_key]
    try:
        proc = subprocess.run(
            argv,
            cwd=check["resolved_path"],
            capture_output=True,
            text=True,
            timeout=10,
            shell=False,
        )
        return {
            "ok": proc.returncode == 0,
            "command_key": command_key,
            "cwd": check["resolved_path"],
            "exit_code": proc.returncode,
            "stdout": redact_text((proc.stdout or "")[:8000]),
            "stderr": redact_text((proc.stderr or "")[:2000]),
        }
    except subprocess.TimeoutExpired:
        return {"ok": False, "code": "COMMAND_TIMEOUT", "error": f"Command '{command_key}' timed out"}
    except Exception as exc:
        return {"ok": False, "code": "COMMAND_ERROR", "error": str(exc)}


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-terminal", version="1.7.0")
    srv.register_tool(
        "terminal_run_readonly",
        "Run a strictly allowlisted read-only developer inspection command inside an approved workspace directory.",
        {
            "type": "object",
            "properties": {
                "command_key": {"type": "string", "enum": sorted(READONLY_ALLOWLIST.keys())},
                "cwd": {"type": "string"},
            },
            "required": ["command_key"],
        },
        lambda a: run_readonly_command(str(a.get("command_key") or ""), a.get("cwd")),
        {"readOnlyHint": True},
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()
