#!/usr/bin/env python3
"""Phase A — Browser Automation & Session Manager MCP Server (`studio-browser`).

Manages isolated Playwright browser sessions with:
- Session IDs, tab IDs, max tab limits, idle timeout, and explicit cleanup.
- Strict SSRF URL validation before navigation (blocks localhost, RFC1918, metadata, file://, javascript://).
- Separation of read-only sessions vs interactive/download actions.
- Never silently reuses personal browser profiles or exposes cookies/tokens.
- Honest runtime detection: reports `BLOCKED` when Node.js/Playwright is not installed.
"""
from __future__ import annotations

import shutil
import sys
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

STUDIO_ROOT = Path(__file__).resolve().parent.parent.parent.parent
if str(STUDIO_ROOT) not in sys.path:
    sys.path.insert(0, str(STUDIO_ROOT))

from integrations.mcp.servers._stdio_server import StdioMCPServer
from integrations.plugins.security import validate_external_url

MAX_TABS_PER_SESSION = 6


def detect_browser_backend() -> dict[str, Any]:
    """Check whether Microsoft @playwright/mcp (Node 20+) or Python playwright is installed."""
    node_path = shutil.which("node")
    npx_path = shutil.which("npx")
    py_playwright = False
    try:
        import importlib.util
        py_playwright = importlib.util.find_spec("playwright") is not None
    except Exception:
        py_playwright = False
    ready = bool((node_path and npx_path) or py_playwright)
    return {
        "ok": True,
        "backend_ready": ready,
        "lifecycle_state": "engine_not_wired" if ready else "browser_runtime_unavailable",
        "node_available": bool(node_path),
        "npx_available": bool(npx_path),
        "python_playwright_available": py_playwright,
        "recommended_server": "@playwright/mcp (official Microsoft Playwright MCP)",
        "setup_hint": (
            None
            if ready
            else "Install Node.js 20+ (brew install node) and run `npx -y @playwright/mcp@latest --headless` or install Python `playwright` + `playwright install chromium`."
        ),
    }


def _engine_not_wired(action: str) -> dict[str, Any]:
    """PD-QA-002: this manager owns session state only; it must never report
    success for browser actions it did not perform. Real navigation runs in
    the official Playwright MCP server (see catalogue plugin
    `playwright-browser-official`); until that engine is attached here,
    fail honestly with the exact command that does perform the action."""
    return {
        "ok": False,
        "code": "BROWSER_ENGINE_NOT_WIRED",
        "status": "FAILED",
        "error": (
            f"studio-browser session manager cannot perform '{action}': no live "
            "browser engine is attached. Run the official Playwright MCP server "
            "(`npx -y @playwright/mcp@latest --headless`) and navigate through it; "
            "this server only validates URLs (SSRF) and tracks session state."
        ),
        "engine_command": "npx -y @playwright/mcp@latest --headless",
    }


class BrowserSessionManager:
    """Tracks isolated browser session state, tab limits, and SSRF/security boundaries."""

    def __init__(self, max_tabs: int = MAX_TABS_PER_SESSION):
        self.max_tabs = max_tabs
        self.sessions: dict[str, dict[str, Any]] = {}

    def open_session(self, read_only: bool = True, profile_mode: str = "ephemeral") -> dict[str, Any]:
        if profile_mode != "ephemeral":
            return {
                "ok": False,
                "code": "PERSONAL_PROFILE_BLOCKED",
                "error": "Personal browser profiles are disabled by default; explicit owner authorization is required.",
            }
        sid = f"bsess-{uuid.uuid4().hex[:10]}"
        tab_id = f"tab-{uuid.uuid4().hex[:8]}"
        now = datetime.now(timezone.utc).isoformat()
        self.sessions[sid] = {
            "session_id": sid,
            "read_only": bool(read_only),
            "profile_mode": "ephemeral",
            "created_at": now,
            "tabs": {tab_id: {"tab_id": tab_id, "url": "about:blank", "title": ""}},
            "active_tab_id": tab_id,
            "status": "open",
        }
        return {"ok": True, "session": self.sessions[sid], "backend": detect_browser_backend()}

    def new_tab(self, session_id: str) -> dict[str, Any]:
        sess = self.sessions.get(session_id)
        if not sess:
            return {"ok": False, "code": "SESSION_NOT_FOUND", "error": f"Browser session '{session_id}' not found"}
        if len(sess["tabs"]) >= self.max_tabs:
            return {
                "ok": False,
                "code": "MAX_TABS_EXCEEDED",
                "error": f"Session '{session_id}' reached maximum tab limit ({self.max_tabs})",
            }
        tab_id = f"tab-{uuid.uuid4().hex[:8]}"
        sess["tabs"][tab_id] = {"tab_id": tab_id, "url": "about:blank", "title": ""}
        sess["active_tab_id"] = tab_id
        return {"ok": True, "session_id": session_id, "tab_id": tab_id, "tab_count": len(sess["tabs"])}

    def navigate(self, session_id: str, url: str, tab_id: str | None = None, resolve_dns: bool = False) -> dict[str, Any]:
        sess = self.sessions.get(session_id)
        if not sess:
            return {"ok": False, "code": "SESSION_NOT_FOUND", "error": f"Browser session '{session_id}' not found"}
        check = validate_external_url(url, resolve_dns=resolve_dns)
        if not check["ok"]:
            return {"ok": False, "code": check["code"], "error": check["error"], "url": url}

        backend = detect_browser_backend()
        if not backend["backend_ready"]:
            return {
                "ok": False,
                "code": "BROWSER_RUNTIME_BLOCKED",
                "status": "BLOCKED",
                "error": "Live Playwright browser engine is not installed in this environment.",
                "setup_hint": backend["setup_hint"],
                "validated_url": check["url"],
            }
        tid = tab_id or sess["active_tab_id"]
        if tid not in sess["tabs"]:
            return {"ok": False, "code": "TAB_NOT_FOUND", "error": f"Tab '{tid}' not found in session '{session_id}'"}
        # PD-QA-002: do not mutate tab state or claim navigation happened.
        return {**_engine_not_wired("navigate"), "session_id": session_id, "tab_id": tid, "url": check["url"], "validated_url": check["url"]}

    def interact(self, session_id: str, action: str, selector: str) -> dict[str, Any]:
        sess = self.sessions.get(session_id)
        if not sess:
            return {"ok": False, "code": "SESSION_NOT_FOUND", "error": f"Browser session '{session_id}' not found"}
        if sess.get("read_only", True):
            return {
                "ok": False,
                "code": "READ_ONLY_SESSION",
                "error": f"Action '{action}' is blocked in read-only browser session '{session_id}'",
            }
        backend = detect_browser_backend()
        if not backend["backend_ready"]:
            return {
                "ok": False,
                "code": "BROWSER_RUNTIME_BLOCKED",
                "status": "BLOCKED",
                "error": "Playwright runtime is not installed in this environment.",
                "setup_hint": backend["setup_hint"],
            }
        # PD-QA-002: same honesty rule as navigate(); never fake an interaction.
        return {**_engine_not_wired(action), "session_id": session_id, "action_requested": action, "selector": selector}

    def close_session(self, session_id: str) -> dict[str, Any]:
        removed = self.sessions.pop(session_id, None)
        if not removed:
            return {"ok": False, "code": "SESSION_NOT_FOUND", "error": f"Browser session '{session_id}' not found"}
        return {"ok": True, "closed_session_id": session_id, "tabs_cleaned": len(removed["tabs"])}


_MANAGER = BrowserSessionManager()


def build_server() -> StdioMCPServer:
    srv = StdioMCPServer("studio-browser", version="1.7.0")
    srv.register_tool(
        name="browser_status",
        description="Inspect Playwright browser runtime availability and active isolated browser sessions.",
        input_schema={"type": "object", "properties": {}},
        handler=lambda a: {**detect_browser_backend(), "active_sessions": len(_MANAGER.sessions)},
        annotations={"readOnlyHint": True},
    )
    srv.register_tool(
        name="browser_open_session",
        description="Open an isolated ephemeral browser session (read-only by default).",
        input_schema={
            "type": "object",
            "properties": {
                "read_only": {"type": "boolean", "default": True},
                "profile_mode": {"type": "string", "enum": ["ephemeral"], "default": "ephemeral"},
            },
        },
        handler=lambda a: _MANAGER.open_session(
            read_only=bool(a.get("read_only", True)),
            profile_mode=str(a.get("profile_mode") or "ephemeral"),
        ),
    )
    srv.register_tool(
        name="browser_navigate",
        description="Validate a public URL against SSRF policy and navigate a browser session tab.",
        input_schema={
            "type": "object",
            "properties": {
                "session_id": {"type": "string"},
                "url": {"type": "string"},
                "tab_id": {"type": "string"},
            },
            "required": ["session_id", "url"],
        },
        handler=lambda a: _MANAGER.navigate(
            session_id=str(a.get("session_id") or ""),
            url=str(a.get("url") or ""),
            tab_id=a.get("tab_id"),
        ),
    )
    srv.register_tool(
        name="browser_close_session",
        description="Close an isolated browser session and clean up all tabs.",
        input_schema={
            "type": "object",
            "properties": {"session_id": {"type": "string"}},
            "required": ["session_id"],
        },
        handler=lambda a: _MANAGER.close_session(str(a.get("session_id") or "")),
    )
    return srv


if __name__ == "__main__":
    build_server().serve_forever()
